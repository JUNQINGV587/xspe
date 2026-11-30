;; SPDX-License-Identifier: GPL-3.0-or-later
;; a host function called with the wrong number of arguments
(in-package :core)
(define-entry main "main" () (host-write-dec 1 2 3) (host-newline))
