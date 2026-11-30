;;;; float.lisp - IEEE 754 bit views of floats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Floating point semantics that must be bit exact (PPU FPSCR behaviour, SPU
;;;; single precision with its flush-to-zero and no infinities) are written on
;;;; the bit patterns; these convert between a float and its bits.

(in-package :core)

;; IEEE 754 without traps, as ctil and the C it emits compute: overflow gives
;; an infinity, invalid operations a NaN (ECL traps by default)
#+ecl (eval-when (:compile-toplevel :load-toplevel :execute) (ext:trap-fpe t nil))

(defun f32-bits (x)
  "the IEEE single bits of X, as (unsigned-byte 32)"
  #+ctil (%float-bits (float x 1.0))
  #-ctil (si:single-float-bits (float x 1.0)))

(defun bits-f32 (u)
  "the single float whose IEEE bits are U"
  #+ctil (%bits-float (ldb (byte 32 0) u) nil)
  #-ctil (si:bits-single-float (ldb (byte 32 0) u)))

(defun f64-bits (x)
  "the IEEE double bits of X, as (unsigned-byte 64)"
  #+ctil (%float-bits (float x 1d0))
  #-ctil (si:double-float-bits (float x 1d0)))

(defun bits-f64 (u)
  "the double float whose IEEE bits are U"
  #+ctil (%bits-float (ldb (byte 64 0) u) t)
  #-ctil (si:bits-double-float (ldb (byte 64 0) u)))

;;; Half precision (IEEE binary16), as bits: Common Lisp has no half floats.

(defun f16-bits (x)
  "the binary16 bits of the single X (float bits), rounded to nearest even:
   too large a magnitude gives an infinity, a NaN a quiet NaN, a value below
   the smallest denormal a zero of its sign"
  (declare (type (unsigned-byte 32) x))
  (let ((sign (ash (ldb (byte 1 31) x) 15)) (e (ldb (byte 8 23) x)) (m (ldb (byte 23 0) x)))
    (cond ((= e 255) (logior sign #x7C00 (if (= m 0) 0 #x200)))
          ((>= e 143) (logior sign #x7C00))               ; >= 2^16: beyond 65504 rounds up
          (t
           ;; the value as an integer number of 2^-24 units, rounded to even
           (let* ((full (if (= e 0) m (logior m #x800000)))
                  ;; normal f16 (e >= 113): drop 13 bits; a denormal: units of 2^-24
                  (h (cond ((> e 101)
                            (let* ((s (if (>= e 113) 13 (- 126 e)))
                                   (q (ash full (- s)))
                                   (r (ldb (byte s 0) full))
                                   (half (ash 1 (- s 1))))
                              (when (or (> r half) (and (= r half) (logbitp 0 q))) (setq q (+ q 1)))
                              ;; q: the f16 significand with its implicit bit (normal) or a denormal
                              (if (>= e 113)
                                  (+ (ash (- e 112) 10) (- q #x400))  ; may carry into the exponent
                                  q)))
                           (t 0))))
             (logior sign (min h #x7C00)))))))

(defun bits16-f32 (h)
  "the single float bits of the binary16 H (exact)"
  (declare (type (unsigned-byte 16) h))
  (let ((sign (ash (ldb (byte 1 15) h) 31)) (e (ldb (byte 5 10) h)) (m (ldb (byte 10 0) h)))
    (cond ((= e 31) (logior sign #x7F800000 (ash m 13)))
          ((= e 0) (logior sign (f32-bits (* (float m 1.0) (bits-f32 #x33800000)))))  ; m * 2^-24
          (t (logior sign (ash (+ e 112) 23) (ash m 13))))))
