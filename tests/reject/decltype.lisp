;; SPDX-License-Identifier: GPL-3.0-or-later
;; a declared type with no fixed-width run-time representation
(in-package :core)
(defun f (x) (declare (type integer x)) (+ x 1))
(define-entry main "main" () (host-write-dec (f 3)) (host-newline))
