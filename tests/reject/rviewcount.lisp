;; SPDX-License-Identifier: GPL-3.0-or-later
;; a view (DEFREGS :alias) with more registers than its file: register n of a view is its file's register n
(in-package :core)
(defregs rvx (st :count 8 :width 80 :storage 128) (mm :count 16 :width 64 :alias (st 0)))
(define-entry main "main" () nil)
