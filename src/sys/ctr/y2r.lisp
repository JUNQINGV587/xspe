;;;; y2r.lisp - the Y2R engine: YUV pictures in guest memory converted to RGB, rotated and laid out, by its streams.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; After ScarletNX's src/3ds/gpu/y2r.c and y2r.h ([SCARLETNX], ported from
;;;; Azahar's core/hw/y2r.cpp and the coefficients of
;;;; core/hle/service/cam/y2r_u.cpp at a4b335e, Copyright 2015-2024 Citra
;;;; Emulator Project / Azahar Emulator Project, GPL-2.0-or-later). The
;;;; service (service/y2r.lisp, y2r:u) sets the engine's state below and
;;;; starts it; the engine works on the CPU (ScarletNX also has a Vulkan
;;;; shader, vk/y2r.c, which this port does not follow yet).
;;;;
;;;;   input     *Y2R-IN*: 0 YUV 4:2:2 in 8 bits, 1 4:2:0 in 8 bits, 2 4:2:2
;;;;             in 16, 3 4:2:0 in 16 (the first byte of each sample), 4
;;;;             YUYV interleaved in stream 0
;;;;   output    *Y2R-OUT*: 0 RGBA8, 1 RGB8, 2 RGB5A1, 3 RGB565 (the PICA's
;;;;             0, 1, 3, 2), its alpha *Y2R-ALPHA*
;;;;   picture   *Y2R-WIDTH* (a multiple of 8, at most 1024) x *Y2R-LINES*,
;;;;             taken in strips of 8 lines; each 8x8 tile converted, rotated
;;;;             *Y2R-ROTATION* x 90 degrees (each strip on its own) and laid
;;;;             out linearly or, with *Y2R-BLOCK* 1, in the PICA's 8x8 tiles
;;;;   colour    the coefficients *Y2R-COEF* (0-4 unsigned 2.8 entries of
;;;;             the matrix, 5-7 signed 11.5 offsets)
;;;;   streams   0 Y (or YUYV), 1 U, 2 V, 3 the output; each moved by DMA,
;;;;             *Y2R-UNIT* bytes then *Y2R-GAP* bytes skipped, from
;;;;             *Y2R-ADDR* (a virtual address)

(in-package :sys.ctr)

(declaim (type u32 *y2r-in* *y2r-out* *y2r-rotation* *y2r-block* *y2r-width* *y2r-lines* *y2r-alpha*
               *y2r-conversions*)
         (type (simple-array u32 (8)) *y2r-coef*)
         (type (simple-array u32 (4)) *y2r-addr* *y2r-unit* *y2r-gap* *y2r-span* *y2r-taken*)
         (type (simple-array u32 (8192)) *y2r-tile* *y2r-strip*)
         (type (simple-array u32 (64)) *y2r-rotated*)
         (type (simple-array u8 (16384)) *y2r-in-y*)
         (type (simple-array u8 (4096)) *y2r-in-u* *y2r-in-v*))
(defparameter *y2r-in* 0)
(defparameter *y2r-out* 0)
(defparameter *y2r-rotation* 0)
(defparameter *y2r-block* 0)
(defparameter *y2r-width* 1024)
(defparameter *y2r-lines* 1024)
(defparameter *y2r-alpha* 0)
(defparameter *y2r-conversions* 0)
(defparameter *y2r-coef* (make-array 8 :element-type 'u32 :initial-element 0))
(defparameter *y2r-addr* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *y2r-unit* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *y2r-gap* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *y2r-span* (make-array 4 :element-type 'u32 :initial-element 0)) ; bytes a stream reaches
(defparameter *y2r-taken* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *y2r-tile* (make-array 8192 :element-type 'u32 :initial-element 0)) ; a strip's tiles, 64 each
(defparameter *y2r-strip* (make-array 8192 :element-type 'u32 :initial-element 0))
(defparameter *y2r-rotated* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *y2r-in-y* (make-array 16384 :element-type 'u8 :initial-element 0))
(defparameter *y2r-in-u* (make-array 4096 :element-type 'u8 :initial-element 0))
(defparameter *y2r-in-v* (make-array 4096 :element-type 'u8 :initial-element 0))

(defun y2r-standard (k i)
  "coefficient I of Azahar's standard set K (0 ITU-R BT.601, 1 BT.709, 2 and 3 both scaled to the video range),
   16 bits"
  (declare (type u32 k i))
  (logand #xFFFF
          (case k
            (0 (case i (0 #x100) (1 #x166) (2 #xB6) (3 #x58) (4 #x1C5) (5 (- #x166F)) (6 #x10EE) (otherwise (- #x1C5B))))
            (1 (case i (0 #x100) (1 #x193) (2 #x77) (3 #x2F) (4 #x1DB) (5 (- #x1933)) (6 #xA7C) (otherwise (- #x1D51))))
            (2 (case i (0 #x12A) (1 #x198) (2 #xD0) (3 #x64) (4 #x204) (5 (- #x1BDE)) (6 #x10F2) (otherwise (- #x229B))))
            (otherwise (case i (0 #x12A) (1 #x1CA) (2 #x88) (3 #x36) (4 #x21C) (5 (- #x1F04)) (6 #x99C)
                         (otherwise (- #x2421)))))))

(defun y2r-sample-bytes () (if (or (= *y2r-in* 2) (= *y2r-in* 3)) 2 1))
(defun y2r-420-p () (or (= *y2r-in* 1) (= *y2r-in* 3)))
(defun y2r-pixel-format () (case *y2r-out* (0 0) (1 1) (2 3) (otherwise 2)))

(defun y2r-strip-samples (s rows)
  "the samples stream S takes in a strip of ROWS lines"
  (declare (type u32 s rows))
  (let ((pixels (* rows *y2r-width*)))
    (declare (type u32 pixels))
    (cond ((= s 0) (if (= *y2r-in* 4) (* 2 pixels) pixels))
          ((= *y2r-in* 4) 0)
          ((y2r-420-p) (floor pixels 4))
          (t (floor pixels 2)))))

(defun y2r-check ()
  "1 when the engine converts its state: a width of whole tiles, 8x8 output of whole strips, and streams whose units
   each hold whole samples or pixels and fill each strip exactly, as Azahar's DMA takes them; *Y2R-SPAN* gets the
   bytes each stream reaches (0 for one the input does not use). 0 otherwise"
  (let ((w *y2r-width*) (lines *y2r-lines*) (bpp (isa.pica:pica-pixel-bytes (y2r-pixel-format))) (ok 1))
    (declare (type u32 w lines bpp ok))
    (when (or (> *y2r-in* 4) (> *y2r-out* 3) (> *y2r-rotation* 3) (> *y2r-block* 1) (= w 0) (> w 1024)
              (/= (mod w 8) 0) (= lines 0) (> lines 1024) (and (= *y2r-block* 1) (/= (mod lines 8) 0)))
      (return-from y2r-check 0))
    (dotimes (s 4)
      (setf (aref *y2r-span* s) 0)
      (unless (and (/= s 3) (= (y2r-strip-samples s 8) 0))
        (let ((size (cond ((= s 3) bpp) ((and (= s 0) (= *y2r-in* 4)) 1) (t (y2r-sample-bytes))))
              (unit (aref *y2r-unit* s)) (units 0))
          (declare (type u32 size unit units))
          (if (or (= unit 0) (/= (mod unit size) 0))
              (setq ok 0)
              (let ((per (floor unit size)))
                (declare (type u32 per))
                (dotimes (k (floor (+ lines 7) 8))
                  (let* ((rows (min 8 (- lines (* 8 k)))) (n (if (= s 3) (* rows w) (y2r-strip-samples s rows))))
                    (declare (type u32 rows n))
                    (if (/= (mod n per) 0) (setq ok 0) (setq units (+ units (floor n per))))))
                (when (> units 0)
                  (setf (aref *y2r-span* s) (- (* units (+ unit (aref *y2r-gap* s))) (aref *y2r-gap* s)))))))))
    ok))

(defun y2r-offset (s i)
  "the offset from stream S's start of byte I of its data, as its DMA moves it"
  (declare (type u32 s i))
  (let ((unit (aref *y2r-unit* s)))
    (declare (type u32 unit))
    (+ (* (floor i unit) (+ unit (aref *y2r-gap* s))) (mod i unit))))

(defun y2r-clamp (x)
  (declare (type s32 x))
  (if (< x 0) 0 (if (> x 255) 255 x)))

(defun y2r-coef (i) (declare (type u32 i)) (sext 16 (aref *y2r-coef* i)))

(defun y2r-pixel (yy u v)
  "ConvertYUVToRGB of one sample -> R G B in bits 24-31, 16-23, 8-15"
  (declare (type s32 yy u v))
  (let* ((cy (* (y2r-coef 0) yy))
         (r (+ cy (* (y2r-coef 1) v)))
         (g (- cy (* (y2r-coef 2) v) (* (y2r-coef 3) u)))
         (b (+ cy (* (y2r-coef 4) u))))
    (declare (type s32 cy r g b))
    (setq r (ash (+ (ash r -3) (y2r-coef 5) #x18) -5)
          g (ash (+ (ash g -3) (y2r-coef 6) #x18) -5)
          b (ash (+ (ash b -3) (y2r-coef 7) #x18) -5))
    (logior (ash (y2r-clamp r) 24) (ash (y2r-clamp g) 16) (ash (y2r-clamp b) 8))))

(defun y2r-receive (rows)
  "ReceiveData: each input's samples for a strip of ROWS lines, the first byte of each"
  (declare (type u32 rows))
  (dotimes (s 3)
    (let ((count (y2r-strip-samples s rows)) (size (if (and (= s 0) (= *y2r-in* 4)) 1 (y2r-sample-bytes)))
          (at (aref *y2r-addr* s)) (taken (aref *y2r-taken* s)))
      (declare (type u32 count size at taken))
      (dotimes (i count)
        (let ((x (rd8 (wrap 32 (+ at (y2r-offset s (* (+ taken i) size)))))))
          (declare (type u32 x))
          (case s
            (0 (setf (aref *y2r-in-y* i) x))
            (1 (setf (aref *y2r-in-u* i) x))
            (otherwise (setf (aref *y2r-in-v* i) x)))))
      (setf (aref *y2r-taken* s) (+ taken count))))
  nil)

(defun y2r-convert-strip (rows)
  "the strip's samples into *Y2R-TILE*, tile x / 8, pixel y * 8 + x mod 8"
  (declare (type u32 rows))
  (let ((w *y2r-width*))
    (declare (type u32 w))
    (dotimes (y rows)
      (dotimes (x w)
        (let ((yy 0) (u 0) (v 0))
          (declare (type s32 yy u v))
          (cond ((= *y2r-in* 4)
                 (setq yy (aref *y2r-in-y* (* 2 (+ (* y w) x)))
                       u (aref *y2r-in-y* (+ (* 2 (+ (* y w) (* 2 (floor x 2)))) 1))
                       v (aref *y2r-in-y* (+ (* 2 (+ (* y w) (* 2 (floor x 2)))) 3))))
                ((y2r-420-p)
                 (setq yy (aref *y2r-in-y* (+ (* y w) x))
                       u (aref *y2r-in-u* (floor (+ (* (floor y 2) w) x) 2))
                       v (aref *y2r-in-v* (floor (+ (* (floor y 2) w) x) 2))))
                (t
                 (setq yy (aref *y2r-in-y* (+ (* y w) x))
                       u (aref *y2r-in-u* (floor (+ (* y w) x) 2))
                       v (aref *y2r-in-v* (floor (+ (* y w) x) 2)))))
          (setf (aref *y2r-tile* (+ (* 64 (floor x 8)) (* y 8) (mod x 8))) (y2r-pixel yy u v))))))
  nil)

(defun y2r-lay-out (rows)
  "each tile rotated into place and laid out in *Y2R-STRIP* (as ScarletNX does, a rotated strip's linear layout
   included)"
  (declare (type u32 rows))
  (let ((tiles (floor *y2r-width* 8)) (rot *y2r-rotation*) (out 0))
    (declare (type u32 tiles rot out))
    (dotimes (i tiles)
      (let ((base (* 64 (if (>= rot 2) (- tiles 1 i) i))))
        (declare (type u32 base))
        (dotimes (j (* rows 8))
          (let ((from (case rot
                        (0 j)
                        (1 (+ (* (- rows 1 (mod j rows)) 8) (floor j rows)))
                        (2 (- (* rows 8) 1 j))
                        (otherwise (+ (* (mod j rows) 8) (- 7 (floor j rows)))))))
            (declare (type u32 from))
            (setf (aref *y2r-rotated* (if (= *y2r-block* 1) (isa.pica:pica-morton8 (mod j 8) (floor j 8)) j))
                  (aref *y2r-tile* (+ base from)))))
        (if (= *y2r-block* 1)
            (progn (dotimes (k 64) (setf (aref *y2r-strip* (+ out k)) (aref *y2r-rotated* k)))
                   (setq out (+ out 64)))
            (let ((width (if (logbitp 0 rot) 8 *y2r-width*)) (stride (if (logbitp 0 rot) (* 8 rows) 8)))
              (declare (type u32 width stride))
              (dotimes (y rows)
                (dotimes (x 8)
                  (setf (aref *y2r-strip* (+ out (* y width) x)) (aref *y2r-rotated* (+ (* y 8) x)))))
              (setq out (+ out stride)))))))
  nil)

(defun y2r-send (rows sent)
  "SendData: the strip's ROWS x width pixels, after SENT pixels, in the output format with the alpha"
  (declare (type u32 rows sent))
  (let* ((fmt (y2r-pixel-format)) (bpp (isa.pica:pica-pixel-bytes fmt)) (at (aref *y2r-addr* 3)))
    (declare (type u32 fmt bpp at))
    (dotimes (p (* rows *y2r-width*))
      (let* ((c (aref *y2r-strip* p))
             (v (isa.pica:pica-pixel-encode fmt (logior (ldb (byte 8 24) c) (ash (ldb (byte 8 16) c) 8)
                                                        (ash (ldb (byte 8 8) c) 16) (ash (logand *y2r-alpha* #xFF) 24)))))
        (declare (type u32 c v))
        (dotimes (i bpp)
          (wr8 (wrap 32 (+ at (y2r-offset 3 (+ (* (+ sent p) bpp) i)))) (ldb (byte 8 (* 8 i)) v))))))
  nil)

(defun y2r-convert ()
  "the checked conversion (Y2R-CHECK) of the engine's state, its streams read and written"
  (let ((sent 0))
    (declare (type u32 sent))
    (dotimes (s 4) (setf (aref *y2r-taken* s) 0))
    (dotimes (k (floor (+ *y2r-lines* 7) 8))
      (let ((rows (min 8 (- *y2r-lines* (* 8 k)))))
        (declare (type u32 rows))
        (y2r-receive rows)
        (y2r-convert-strip rows)
        (y2r-lay-out rows)
        (y2r-send rows sent)
        (setq sent (+ sent (* rows *y2r-width*)))))
    (setq *y2r-conversions* (wrap 32 (+ *y2r-conversions* 1))))
  nil)
