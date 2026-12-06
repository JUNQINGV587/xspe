;; SPDX-License-Identifier: GPL-3.0-or-later
;; LUT3 with a constant table past 8 bits: no truth table of three inputs
(in-package :core)
(define-entry main "main" () (host-write-dec (lut3 32 #x1C0 5 6 7)) (host-newline))
