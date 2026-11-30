;; SPDX-License-Identifier: GPL-3.0-or-later
;; consing at run time: LIST has no run-time definition
(in-package :core)
(define-entry main "main" () (host-write-dec (length (list 1 2))) (host-newline))
