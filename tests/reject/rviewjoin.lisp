;; SPDX-License-Identifier: GPL-3.0-or-later
;; a view of two files (DEFREGS :join) whose width is not the sum of theirs
(in-package :core)
(defregs rvx (a :count 2 :width 64) (b :count 2 :width 32) (c :count 2 :width 128 :join (a b)))
(define-entry main "main" () nil)
