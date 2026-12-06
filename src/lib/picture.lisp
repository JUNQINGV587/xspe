;;;; picture.lisp - a machine's picture given pixel by pixel: its hash, and the picture shown through the presenter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine that knows its picture's size (width + 65536 x height, 0 for
;;;; none) and each pixel's value at X, Y defines with these
;;;;
;;;;   (DEFINE-PICTURE-HASH NAME SIZE (X Y) PIXEL)  NAME: a 64-bit FNV-1a hash
;;;;       of the pixels, row by row (what --frame-hash prints and the tests
;;;;       compare); PIXEL a value of up to 64 bits
;;;;   (DEFINE-PICTURE-SHOW NAME SIZE (X Y) PIXEL)  NAME: the picture through
;;;;       the presenter (src/present: present-picture, its pixels #xRRGGBBAA
;;;;       here), or black when it has no size or the presenter refuses it;
;;;;       only where the presenter is loaded (a machine's show.lisp)
;;;;   (PICTURE-FRAME-END FRAMES PRESENT-EVERY SHOW HASH-EVERY HASH SIZE)  at
;;;;       a frame's end: (SHOW) one frame in PRESENT-EVERY, and every
;;;;       HASH-EVERY frames (0: never) the line `frame F hash H size WxH'
;;;;       with (HASH)'s value (--frame-hash)
;;;;
;;;; SIZE and PIXEL are forms, PIXEL over X and Y. The N64, the PS1 and the
;;;; GameCube use them (src/sys/*/present.lisp, show.lisp); the PS1's frame
;;;; line also counts its draws, so it says its own.

(in-package :lib)

(defmacro define-picture-hash (name size (x y) pixel)
  `(defun ,name ()
     (let* ((s ,size) (w (logand s #xFFFF)) (h (ash s -16)) (hash #xCBF29CE484222325))
       (declare (type u64 hash))
       (dotimes (,y h)
         (dotimes (,x w)
           (setq hash (wrap 64 (* (logxor hash ,pixel) #x100000001B3)))))
       hash)))

(defmacro define-picture-show (name size (x y) pixel)
  (flet ((present (s)
           (or (and (find-package :present) (find-symbol s :present))
               (error "define-picture-show ~S: the presenter (~A) is not loaded" name s))))
    `(defun ,name ()
       (let* ((s ,size) (w (logand s #xFFFF)) (h (ash s -16)))
         (if (or (= w 0) (= h 0) (/= (,(present "PRESENT-PICTURE") w h) 1))
             (,(present "PRESENT-SHOW-BLACK"))
             (let ((i 0))
               (declare (type u32 i))
               (dotimes (,y h)
                 (dotimes (,x w)
                   ;; #xRRGGBBAA to R G B A bytes (#xAABBGGRR)
                   (,(present "PRESENT-PICTURE-PUT") i (bswap 32 ,pixel))
                   (setq i (+ i 1))))
               (,(present "PRESENT-SHOW")))))
       nil)))

(defmacro picture-frame-end (frames present-every show hash-every hash size)
  `(progn
     (when (= (mod ,frames ,present-every) 0)
       (,show))
     (when (and (/= ,hash-every 0) (= (mod ,frames ,hash-every) 0))
       (let ((s ,size))
         (say 0 "frame " (udec ,frames) " hash " (hex (,hash) 16) " size "
              (udec (logand s #xFFFF)) "x" (udec (ash s -16)))))))
