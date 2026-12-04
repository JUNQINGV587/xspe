;;;; cases.lisp - DEFCASES: the cases of sem.lisp, collected at compile time from the files after this one.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *cases* nil "(name steps code): run by sem.lisp for each model")
  (defmacro defcases (&rest cs) `(eval-when (:compile-toplevel :load-toplevel :execute)
                                   (setq *cases* (append *cases* ',cs)))))
