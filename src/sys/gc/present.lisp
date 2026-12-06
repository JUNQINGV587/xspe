;;;; present.lisp - the GameCube's picture: the XFB the VI scans out, hashed and handed to whoever shows it, once a field.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The picture is the external framebuffer (XFB) in MEM1, Y'CbCr 4:2:2
;;;; (two pixels in 4 bytes: Y0, Cb, Y1, Cr), WPL * 16 pixels a line, a
;;;; field's lines STD * 32 bytes apart from TFBL's (the top field) or
;;;; BFBL's (the bottom) address ([DOLPHIN] VideoInterface.cpp OutputField:
;;;; fbWidth, fbStride, the XFB addresses; vi.lisp). An interlaced mode (an
;;;; odd number of half-lines in the even field, NIN clear) shows both
;;;; fields woven, 2 * ACV lines, the top field's on the even ones; a
;;;; progressive one the top field's ACV lines. Each pixel becomes RGB by
;;;; ITU-R BT.601's inverse ([DOLPHIN] TextureDecoder_Common.cpp, the XFB
;;;; texel: R = 1.164 (Y - 16) + 1.596 (Cr - 128), G = 1.164 (Y - 16) -
;;;; 0.392 (Cb - 128) - 0.813 (Cr - 128), B = 1.164 (Y - 16) + 2.017 (Cb -
;;;; 128)), here in 8-bit fixed point (298, 409, 100, 208, 516 / 256,
;;;; rounded), clamped. A pixel outside MEM1 is black. No picture: the VI
;;;; off (ENB clear), no XFB address, no width or no lines; a picture
;;;; larger than 720 x 576 is not shown (said once). Not described (a
;;;; gap): the VI's horizontal scaler and filter, XOFF, the 3D mode.
;;;;
;;;; At each field's end (VI-FIELD-DONE): the pads' poll (si.lisp), the
;;;; frame counted, the picture shown one frame in *PRESENT-EVERY* by
;;;; GC-SHOW (show.lisp defines it again over the presenter; the machine
;;;; alone shows nothing) and hashed every *HASH-EVERY* frames (a 64-bit
;;;; FNV-1a of its #xRRGGBBAA pixels: what the tests compare), as the N64
;;;; does (src/lib/picture.lisp).

(in-package :sys.gc)

(defconstant +picture-max+ (* 720 576))

(declaim (type u64 *hash-every* *present-every*) (type u8 *picture-refused*))
(defparameter *hash-every* 0)
(defparameter *present-every* 1)
(defparameter *picture-refused* 0)

(defun xfb-picture-size ()
  "the picture's width + 65536 * height, or 0 when the VI shows nothing"
  (let* ((w (vi-width)) (lines (vi-acv)) (h (if (vi-interlaced-p) (* 2 lines) lines)))
    (declare (type u32 w lines h))
    (cond ((or (not (logbitp 0 (vi-reg #x02))) (= (vi-xfb-address 0) 0) (= w 0) (= h 0)) 0)
          ((> (* w h) +picture-max+)
           (when (= *picture-refused* 0)
             (setq *picture-refused* 1)
             (say 0 "vi: a picture of " (udec w) "x" (udec h) " is larger than " (udec +picture-max+)
                  " pixels: not shown"))
           0)
          (t (+ w (* 65536 h))))))

(defun clamp8 (v)
  (declare (type (signed-byte 32) v))
  (cond ((< v 0) 0) ((> v 255) 255) (t v)))

(defun xfb-pixel (x y)
  "the picture's pixel X, Y as #xRRGGBBAA"
  (declare (type u32 x y))
  (let* ((interlaced (vi-interlaced-p))
         (field (if interlaced (logand y 1) 0))
         (line (if interlaced (ash y -1) y))
         (a (+ (vi-xfb-address field) (* line (vi-stride-bytes)) (* 4 (ash x -1)))))
    (declare (type u32 field line) (type u64 a))
    (if (> (+ a 4) +mem1-size+)
        #xFF
        (let* ((w (mem-read 32 a))
               (yy (- (if (= (logand x 1) 0) (ldb (byte 8 24) w) (ldb (byte 8 8) w)) 16))
               (cb (- (ldb (byte 8 16) w) 128)) (cr (- (ldb (byte 8 0) w) 128))
               (c (* 298 yy)))
          (declare (type u32 w) (type (signed-byte 32) yy cb cr c))
          (logior (ash (clamp8 (ash (+ c (* 409 cr) 128) -8)) 24)
                  (ash (clamp8 (ash (- c (* 100 cb) (* 208 cr) -128) -8)) 16)
                  (ash (clamp8 (ash (+ c (* 516 cb) 128) -8)) 8)
                  #xFF)))))

;; a 64-bit FNV-1a hash of the picture's pixels (src/lib/picture.lisp)
(define-picture-hash gc-frame-hash (xfb-picture-size) (x y) (xfb-pixel x y))

;; the binary defines it again (show.lisp): no direct calls
(declaim (notinline gc-show))
(defun gc-show ()
  "show the picture: nothing without a presenter"
  nil)

(defun vi-field-done (bottom)
  "a field ended: the pads' poll, the frame, the picture shown and hashed"
  (declare (type u8 bottom) (ignore bottom))
  (si-poll-field)
  (setq *frames* (+ *frames* 1))
  (picture-frame-end *frames* *present-every* gc-show *hash-every* gc-frame-hash (xfb-picture-size))
  (when (and (/= *frame-limit* 0) (>= *frames* *frame-limit*) (= *gc-stop* 0))
    (setq *gc-stop* 1))
  nil)
