;;;; lower.lisp - the reference Voodoo lowered to C: the cases of raster.lisp's kinds, as sums.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The description is in the static subset: this entry point draws a Gouraud, textured,
;;;; depth-tested, fogged and blended scene through VD-WRITE and prints the sum of the frame
;;;; buffer's words, which must be the evaluator's (voodoo_lower: the same file evaluated).

(in-package :isa.voodoo)

(declaim (type vd *vl*))
(defvar *vl* (make-vd))

(defun vl-w (addr v) (vd-write *vl* addr v))

(defun vl-sum ()
  (let ((s 0))
    (declare (type u64 s))
    (dotimes (i 65536) (setq s (wrap 64 (+ (* s 31) (aref (vd-fb *vl*) i)))))
    s))

(defun vl-tri (ax ay bx by cx cy)
  (vl-w (vd-reg-address "vertexAx") ax) (vl-w (vd-reg-address "vertexAy") ay)
  (vl-w (vd-reg-address "vertexBx") bx) (vl-w (vd-reg-address "vertexBy") by)
  (vl-w (vd-reg-address "vertexCx") cx) (vl-w (vd-reg-address "vertexCy") cy)
  (vl-w (vd-reg-address "triangleCMD") 0))

(define-entry main "main" ()
  (vd-reset *vl*)
  (vl-w (vd-reg-address "fbiInit1") #x40)              ; 4 tiles: 256-pixel rows
  (vl-w (vd-reg-address "fbiInit2") (ash 32 11))       ; 32 pages: 64 rows a buffer
  (vl-w (vd-reg-address "clipLeftRight") 256) (vl-w (vd-reg-address "clipLowYHighY") 64)
  (vl-w (vd-reg-address "zaColor") #xFFFF) (vl-w (vd-reg-address "color1") #x204080)
  (vl-w (vd-reg-address "fbzMode") #x0730)            ; RGB and aux writes, depth less (1), dither
  (vl-w (vd-reg-address "fastfillCMD") 0)
  ;; a checker texture: 16-bit 565 at level 0
  (vl-w (+ (vd-reg-address "textureMode") #x800) (logior #x08241000 (ash 10 8)))
  (dotimes (t0 64)
    (dotimes (w 32)
      (vd-tex-write *vl* (logior #x800000 (ash t0 9) (ash w 2))
                    (if (= (logand (logxor t0 w) 4) 0) #xF800F800 #x001F001F))))
  (vl-w (vd-reg-address "fbzColorPath") (logior (ash 1 27) (ash 1 4) (ash 1 26) #x1 (ash 1 13) (ash 1 10)))
  (vl-w (+ (vd-reg-address "dSdX") #x800) (ash 1 18)) (vl-w (+ (vd-reg-address "dTdY") #x800) (ash 1 18))
  (vl-w (vd-reg-address "startR") (ash 255 12)) (vl-w (vd-reg-address "dGdX") (ash 2 12))
  (vl-w (vd-reg-address "startZ") (ash #x8000 12)) (vl-w (vd-reg-address "dZdY") (ash #x100 12))
  (vl-w (vd-reg-address "startA") (ash 160 12))
  (vl-w (vd-reg-address "alphaMode") (logior #x10 (ash 1 8) (ash 5 12)))
  (vl-w (vd-reg-address "fogMode") #x9) (vl-w (vd-reg-address "fogColor") #x8080FF)
  (vl-tri (* 16 3) (* 16 2) (* 16 1) (* 16 40) (* 16 120) (* 16 60))
  (vl-tri 37 21 (* 16 90) (* 16 30) (* 16 60) (* 16 63))
  (host-write-string "pixels out ")
  (host-write-udec (vd-pixels-out *vl*))
  (host-write-string ", z fails ")
  (host-write-udec (vd-zfunc-fail *vl*))
  (host-write-string ", sum ")
  (host-write-udec (vl-sum))
  (host-newline)
  0)
