;;;; gpulcd.lisp - the 3DS's two LCDs: the frame buffers they scan out, shown at each vblank.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The top screen is 400 x 240, the bottom one 320 x 240. Their frame
;;;; buffers are stored portrait: 240 pixels a row, one row per screen
;;;; column from the left, each row from the bottom of the screen up, so
;;;; screen pixel (x, y) is at row x, column 239 - y [SCARLETNX]
;;;; (gpu/present.c: libctru's console draws (x, y) at x * 240 + 239 - y).
;;;; A row is STRIDE bytes (240 times the pixel's when 0); the format's low
;;;; 3 bits are the colour buffer formats (RGBA8 RGB8 RGB565 RGB5A1 RGBA4)
;;;; [3DBREW] "GPU/External Registers" *(unverified)*.
;;;;
;;;;   (ctr-lcd-set-fb screen left right stride format): SCREEN 0 top, 1
;;;;     bottom; LEFT and RIGHT (RIGHT the stereoscopic image, not shown)
;;;;     the process's virtual addresses, as GSP's FrameBufferInfo gives
;;;;     them (libctru's framebuf0_vaddr), held as physical as the LCD
;;;;     registers hold them: Azahar's SetBufferSwap converts them so
;;;;     [AZAHAR] (core/hle/service/gsp/gsp_gpu.cpp); an address no
;;;;     virtual page maps is taken as physical already;
;;;;   (lcd-pixel screen x y): pixel (X, Y) of SCREEN's frame buffer, ARGB;
;;;;   (ctr-gpu-vblank): once a frame: both screens as one 400 x 480 picture,
;;;;     the top above, the bottom centred below it, through the presenter
;;;;     (src/present/picture.lisp). A screen with no frame buffer is black.

(in-package :sys.ctr)

(declaim (type (simple-array (unsigned-byte 32) (8)) *lcd*))
(defparameter *lcd* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)) ; per screen: left stride format set
(declaim (type u32 *lcd-sets* *lcd-shown* *lcd-vblanks*))
(defparameter *lcd-sets* 0)
(defparameter *lcd-shown* 0)
(defparameter *lcd-vblanks* 0)

(defconstant +lcd-width+ 400)
(defconstant +lcd-height+ 480)

(defun ctr-lcd-set-fb (screen left right stride format)
  "the frame buffers screen SCREEN (0 top, 1 bottom) scans out from the next vblank"
  (declare (type u32 screen left right stride format) (ignore right))
  (let ((at (* 4 (min screen 1))) (pa (ctr-vaddr->paddr left)))
    (setf (aref *lcd* at) (if (= pa 0) left pa) (aref *lcd* (+ at 1)) stride (aref *lcd* (+ at 2)) (ldb (byte 3 0) format)
          (aref *lcd* (+ at 3)) 1))
  (setq *lcd-sets* (wrap 32 (+ *lcd-sets* 1)))
  (say 2 "lcd: screen " (udec screen) " frame buffer " (hex left 8) " stride " (udec stride) " format "
       (hex format 8))
  nil)

(defun lcd-pixel (screen x y)
  "pixel (X, Y) of screen SCREEN's frame buffer as ARGB (opaque); black where it has none"
  (declare (type u32 screen x y))
  (let* ((at (* 4 screen)) (left (aref *lcd* at)) (fmt (aref *lcd* (+ at 2)))
         (bpp (isa.pica:pica-pixel-bytes fmt))
         (stride (if (/= (aref *lcd* (+ at 1)) 0) (aref *lcd* (+ at 1)) (* 240 bpp)))
         (va (if (or (= left 0) (= bpp 0)) 0 (ctr-paddr->vaddr left))))
    (declare (type u32 left fmt bpp stride va))
    (if (= va 0)
        #xFF000000
        (logior #xFF000000
                (isa.pica:pica-pixel-decode fmt (va-read (wrap 32 (+ va (* x stride) (* (- 239 y) bpp))) bpp))))))

(defun lcd-screen (screen x0 w)
  "screen SCREEN (W pixels wide) into the picture's rows from (* 240 SCREEN), at column X0"
  (declare (type u32 screen x0 w))
  (let ((row0 (* 240 screen)))
    (declare (type u32 row0))
    (dotimes (y 240)
      (dotimes (x w)
        (present:present-picture-put (+ x0 x (* (+ row0 y) +lcd-width+)) (lcd-pixel screen x y)))))
  nil)

(defun ctr-gpu-vblank ()
  "a vblank: both screens shown"
  (setq *lcd-vblanks* (wrap 32 (+ *lcd-vblanks* 1)))
  ;; the GPU's targets into memory first: the picture takes the upload buffer from its start
  (ctr-gpu-sync 0 0)
  (when (and (or (= (aref *lcd* 3) 1) (= (aref *lcd* 7) 1))
             (= (present:present-picture +lcd-width+ +lcd-height+) 1))
    (dotimes (i (* +lcd-width+ 240))               ; the bottom screen's sides
      (present:present-picture-put (+ i (* 240 +lcd-width+)) #xFF000000))
    (lcd-screen 0 0 400)
    (lcd-screen 1 40 320)
    (present:present-show)
    (setq *lcd-shown* (wrap 32 (+ *lcd-shown* 1))))
  nil)
