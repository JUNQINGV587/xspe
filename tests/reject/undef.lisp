;; SPDX-License-Identifier: GPL-3.0-or-later
;; a call to a function that is never defined: an error at lowering, not
;; at evaluation (the entry is not run by ctil)
(in-package :core)
(define-entry main "main" () (host-write-dec (no-such-function 3)) (host-newline))
