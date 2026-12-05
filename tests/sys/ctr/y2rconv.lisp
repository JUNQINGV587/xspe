;;;; y2rconv.lisp - the Y2R engine (src/sys/ctr/y2r.lisp) on pictures of our own (ctr_y2r): formats, layouts, rotations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A 16 x 8 picture in the linear heap: Y a ramp (x * 16 + y), U and V
;;;; their own ramps, converted with ITU-R BT.601's coefficients ([SCARLETNX]
;;;; src/3ds/gpu/y2r.c's table). By hand, Y = U = V = 128 gives
;;;; (128, 129, 128): cy = 256 * 128, r = (cy + #x166 * 128) / 8 - #x166F +
;;;; #x18 = 4105, / 32 = 128; g = (cy - #xB6 * 128 - #x58 * 128) / 8 +
;;;; #x10EE + #x18 = 4134, / 32 = 129; b = 128 likewise. Then the same
;;;; picture as YUYV, 4:2:0, in 8x8 tiles, rotated, in RGB565 with a gap
;;;; between transfer units; each output's first pixels and a checksum.

(in-package :sys.ctr)

(defconstant +y+ #x14000000)
(defconstant +u+ #x14001000)
(defconstant +v+ #x14002000)
(defconstant +dst+ #x14010000)

(mem-set-mode 0)
(fc-alloc-linear #x14000000 #x40000)

(defun fill-planes ()
  (dotimes (y 8)
    (dotimes (x 16)
      (wr8 (+ +y+ (* y 16) x) (+ (* x 16) y))))
  (dotimes (i 64)
    (wr8 (+ +u+ i) (logand (+ 64 (* 2 i)) #xFF))
    (wr8 (+ +v+ i) (logand (- 192 (* 2 i)) #xFF))))

(defun stream (s addr unit gap)
  (setf (aref *y2r-addr* s) addr (aref *y2r-unit* s) unit (aref *y2r-gap* s) gap))

(defun setup (in out rotation block)
  (setq *y2r-in* in *y2r-out* out *y2r-rotation* rotation *y2r-block* block *y2r-width* 16 *y2r-lines* 8
        *y2r-alpha* #xFF)
  (dotimes (i 8) (setf (aref *y2r-coef* i) (y2r-standard 0 i))))

(defun run (label bytes)
  "convert, then say LABEL, the check, the first eight output words and a checksum of BYTES output bytes"
  (dotimes (i #x1000) (wr8 (+ +dst+ i) 0))
  (let ((ok (y2r-check)))
    (when (= ok 1) (y2r-convert))
    (format t "~A: check ~D, spans ~X ~X ~X ~X~%  " label ok (aref *y2r-span* 0) (aref *y2r-span* 1)
            (aref *y2r-span* 2) (aref *y2r-span* 3))
    (dotimes (i 8) (format t "~8,'0X " (rd32 (+ +dst+ (* 4 i)))))
    (let ((sum 0))
      (dotimes (i bytes) (setq sum (logand (+ (* sum 31) (rd8 (+ +dst+ i))) #xFFFFFFFF)))
      (format t "~%  checksum ~8,'0X~%" sum))))

(fill-planes)
;; grey by hand: Y U V all 128 at pixel 0
(wr8 +y+ 128) (wr8 +u+ 128) (wr8 +v+ 128)
(setup 0 0 0 0)
(stream 0 +y+ 128 0) (stream 1 +u+ 64 0) (stream 2 +v+ 64 0) (stream 3 +dst+ 512 0)
(run "4:2:2, RGBA8, linear, pixel 0 grey (by hand 808180FF)" 512)
(fill-planes)
(run "4:2:2, RGBA8, linear" 512)
(setup 0 0 0 1)
(run "4:2:2, RGBA8, 8x8 tiles" 512)
(setup 0 0 1 0)
(run "4:2:2, RGBA8, rotated 90" 512)
(setup 0 0 2 1)
(run "4:2:2, RGBA8, rotated 180, tiles" 512)
(setup 1 0 0 0)
(stream 1 +u+ 32 0) (stream 2 +v+ 32 0)
(run "4:2:0, RGBA8, linear" 512)
(setup 0 3 0 0)
(stream 1 +u+ 64 0) (stream 2 +v+ 64 0) (stream 3 +dst+ 32 32)
(run "4:2:2, RGB565, 32-byte units with 32-byte gaps" 512)
;; YUYV: Y0 U Y1 V from the planes' first samples
(dotimes (i 64)
  (wr8 (+ #x14003000 (* 4 i)) (rd8 (+ +y+ (* 2 i)))) (wr8 (+ #x14003001 (* 4 i)) (rd8 (+ +u+ i)))
  (wr8 (+ #x14003002 (* 4 i)) (rd8 (+ +y+ (* 2 i) 1))) (wr8 (+ #x14003003 (* 4 i)) (rd8 (+ +v+ i))))
(setup 4 1 0 0)
(stream 0 #x14003000 256 0) (stream 3 +dst+ 384 0)
(run "YUYV, RGB8, linear" 384)
(setup 0 0 0 0)
(stream 0 +y+ 100 0) (stream 3 +dst+ 512 0)
(run "a unit of 100 Y samples: refused" 16)
(format t "conversions ~D~%" *y2r-conversions*)
