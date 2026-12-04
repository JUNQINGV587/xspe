;;;; wideabs.lisp - ABS of a signed integer wider than 64 bits, lowered.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;; |x| for x of (signed-byte 128): the low and high 64 bits of the result
(in-package :core)
(declaim (type (signed-byte 128) *x*))
(defvar *x* 0)
(defun wabs (x) (declare (type (signed-byte 128) x)) (abs x))
(defun show (v)
  (declare (type (unsigned-byte 128) v))
  (host-write-udec (ldb (byte 64 64) v)) (host-write-string " ") (host-write-udec (ldb (byte 64 0) v)) (host-newline))
(define-entry main "main" ()
  (setq *x* (- (ash 1 100)))
  (show (wabs *x*))
  (setq *x* (- 5))
  (show (wabs *x*))
  (setq *x* (+ (ash 1 70) 3))
  (show (wabs *x*))
  nil)
#-ctil (main)
