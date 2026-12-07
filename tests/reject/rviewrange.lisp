;; SPDX-License-Identifier: GPL-3.0-or-later
;; a view (DEFREGS :alias) past the end of its file: 16 bits at bit 72 of an 80-bit register
(in-package :core)
(defregs rvx (st :count 8 :width 80 :storage 128) (se :count 8 :width 16 :alias (st 72)))
(define-entry main "main" () nil)
