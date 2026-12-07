;; SPDX-License-Identifier: GPL-3.0-or-later
;; a view (DEFREGS :alias) of a file declared after it
(in-package :core)
(defregs rvx (mm :count 8 :width 64 :alias (st 0)) (st :count 8 :width 80 :storage 128))
(define-entry main "main" () nil)
