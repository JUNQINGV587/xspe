;; SPDX-License-Identifier: GPL-3.0-or-later
;; A function has one definition (#798): defun_again_b.lisp defines PLAIN again and ctil refuses it, naming both
;; files and, for this one, the line of the call of the macro that defines it. HOOK is a generic hook that file
;; defines again under its notinline mark (docs/lisp.md), which is taken; AGAIN, defined twice here, shows that a
;; file may define its own function again.
(defpackage :fa (:use :cl))
(in-package :fa)
(defun hook () :generic)
(defmacro define-plain (value) `(progn (defun plain () ,value)))
(define-plain 1)
(defun again () "again's first definition")
(defun again () "again's second definition, in the same file")
(format t "~a~%" (again))
