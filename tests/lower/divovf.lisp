;;;; divovf.lisp - lowering: a quotient of two 64-bit signed integers that needs 65 bits (-2^63 / -1).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The exact quotient of (signed-byte 64) operands is a (signed-byte 65):
;;;; -2^63 / -1 is 2^63. Wrapped it is -2^63, as the JVM's ldiv gives
;;;; (src/isa/jvm/arith.lisp); it must not trap. TRUNCATE, FLOOR and CEILING
;;;; alike; REM and MOD of the same operands are 0. Expected:
;;;;   8000000000000000 8000000000000000 8000000000000000 0 0
;;;;   FFFFFFFFFFFFFFFD (-7 / 2 truncated: -3) FFFFFFFFFFFFFFFC (floored: -4)
(in-package :core)
(declaim (type (unsigned-byte 64) *a* *b*))
(defvar *a* 0)
(defvar *b* 0)
(defun q (op a b)
  (declare (type (unsigned-byte 8) op) (type (unsigned-byte 64) a b))
  (let ((x (sext 64 a)) (y (sext 64 b)))
    (case op
      (0 (wrap 64 (truncate x y)))
      (1 (wrap 64 (floor x y)))
      (2 (wrap 64 (ceiling x y)))
      (3 (wrap 64 (rem x y)))
      (t (wrap 64 (mod x y))))))
(define-entry main "main" ()
  (setq *a* #x8000000000000000 *b* #xFFFFFFFFFFFFFFFF)
  (dotimes (op 5)
    (host-write-hex (q op *a* *b*) 16)
    (host-write-string " "))
  (host-newline)
  (setq *a* #xFFFFFFFFFFFFFFF9 *b* 2)
  (host-write-hex (q 0 *a* *b*) 16)
  (host-write-string " ")
  (host-write-hex (q 1 *a* *b*) 16)
  (host-newline)
  nil)
#-ctil (main)
