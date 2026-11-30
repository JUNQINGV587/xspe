;; SPDX-License-Identifier: GPL-3.0-or-later
;; an argument against the type its parameter declares
(in-package :core)
(defun f (x) (declare (type (unsigned-byte 8) x)) (+ x 1))
(define-entry main "main" () (host-write-dec (f "a")) (host-newline))
