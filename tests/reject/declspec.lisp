;; SPDX-License-Identifier: GPL-3.0-or-later
;; a malformed type specifier in a declaration
(in-package :core)
(defun f (x) (declare (type (unsigned-byte n) x)) (+ x 1))
(define-entry main "main" () (host-write-dec (f 3)) (host-newline))
