;; SPDX-License-Identifier: GPL-3.0-or-later
;; CATCH/THROW: an unsupported special form in lowered code
(in-package :core)
(define-entry main "main" () (host-write-dec (catch :done (throw :done 1))) (host-newline))
