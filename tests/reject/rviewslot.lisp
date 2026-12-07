;; SPDX-License-Identifier: GPL-3.0-or-later
;; a view of a register file's bits (DEFREGS :alias) given a slot: a view has no storage of its own
(in-package :core)
(defregs rvx (a :count 2 :width 64) (b :count 2 :width 16 :alias (a 0) :slot rvx-b))
(define-entry main "main" () nil)
