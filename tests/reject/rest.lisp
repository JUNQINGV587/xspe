;; SPDX-License-Identifier: GPL-3.0-or-later
;; &rest parameters at run time
(in-package :core)
(defun f (&rest xs) (length xs))
(define-entry main "main" () (host-write-dec (f 1 2)) (host-newline))
