;;;; psenc.lisp - DEFPPCENC: the table of the encodings tools/ppcgen writes (gen/ps.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded before gen/ps.lisp for a model with :paired-singles (files.cmake).
;;;; gen/ps.lisp, from binutils' opcode table, gives each instruction's
;;;; encoding in definsn's notation and its operand fields in assembler order,
;;;;
;;;;   (defppcenc ps_add "000100 frt:5 fra:5 frb:5 ..... 10101 rc:1" :args (frt fra frb))
;;;;
;;;; and DEFPPCENC only records it; ps.lisp's DEFPS takes an instruction's
;;;; encoding from here by its name. Everything here is compile time.

(in-package :isa.ppc)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *ppc-encodings* nil "((name encoding args) ...), from gen/ps.lisp")
  (defun ppc-encoding (name)
    "NAME's (name encoding args) entry, or nil"
    (find name *ppc-encodings* :key #'first)))

(defmacro defppcenc (name encoding &key args)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (list ',name ,encoding ',args) *ppc-encodings*)
     ',name))
