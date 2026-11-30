;; SPDX-License-Identifier: GPL-3.0-or-later
;; a closure as a value at run time
(in-package :core)
(defun adder (n) (lambda (x) (+ x n)))
(define-entry main "main" () (host-write-dec (funcall (adder 1) 2)) (host-newline))
