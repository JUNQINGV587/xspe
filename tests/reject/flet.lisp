;; SPDX-License-Identifier: GPL-3.0-or-later
;; FLET has no run-time lowering (docs/ctil.md, "Not yet")
(in-package :core)
(define-entry main "main" () (flet ((sq (x) (* x x))) (host-write-dec (sq 3))) (host-newline))
