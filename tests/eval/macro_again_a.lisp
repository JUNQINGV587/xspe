;; SPDX-License-Identifier: GPL-3.0-or-later
;; A's macro TWICE, exported; macro_again_b.lisp, in a package that uses A, defines it again (#382). A file
;; may define its own macro again: NOTE's second definition here takes over.
(defpackage :a (:use :cl) (:export #:twice))
(in-package :a)
(defmacro twice (x) `(* 2 ,x))
(defun use-a () (twice 5))
(defmacro note () "note's first definition")
(defmacro note () "note's second definition, in the same file")
(format t "~a~%" (note))
