;; SPDX-License-Identifier: GPL-3.0-or-later
;; nor has LABELS
(in-package :core)
(define-entry main "main" () (labels ((f (n) (if (= n 0) 0 (f (1- n))))) (host-write-dec (f 3))) (host-newline))
