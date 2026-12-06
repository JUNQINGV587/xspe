;;;; searchcache.lisp - PAIR-SEARCH through the build's search cache (tests/isel/searchcache.cmake runs it).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A toy search, counted: the first evaluation with an empty cache searches and keeps the plans, the
;;;; next one reads them back without searching; the plans read back are the same tree, a list they hold
;;;; twice still one list. searchcache-table.lisp and searchcache-symbol.lisp, loaded after it, give plans
;;;; that do not read back as they print.
(in-package :isel)
(defvar *searched* 0)
(defun toy-plans ()
  (incf *searched*)
  (let ((shared (list :op 'isel::cover 1)))
    (list (list 'core::wrap shared shared (vector 1 2) "text" 0.5 -5))))
(let ((p (pair-search "toy" #'toy-plans)))
  (format t "toy: searched ~D; the plans ~:[differ~;the same~]; a list held twice ~:[two lists~;one list~]~%"
          *searched* (let ((*searched* 0)) (same-plans-p p (toy-plans))) (eq (second (first p)) (third (first p)))))
