;; SPDX-License-Identifier: GPL-3.0-or-later
;; UNWIND-PROTECT: an unsupported special form in lowered code
(in-package :core)
(define-entry main "main" () (unwind-protect (host-write-dec 1) (host-newline)))
