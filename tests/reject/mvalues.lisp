;; SPDX-License-Identifier: GPL-3.0-or-later
;; more than one value at run time
(in-package :core)
(define-entry main "main" () (multiple-value-bind (q r) (floor 7 2) (host-write-dec (+ q r))) (host-newline))
