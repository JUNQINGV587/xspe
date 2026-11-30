;;;; defrv.lisp - RISC-V encodings (generated, gen/opcodes.lisp) and DEFRV, an instruction's semantics on its encoding.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings come from the specification's machine-readable form, not
;;;; from a person: tools/rvgen writes gen/opcodes.lisp from riscv-opcodes
;;;; [RVOPC], one line per instruction of the extensions it reads,
;;;;
;;;;   (defrvenc add "0000000 rs2:5 rs1:5 000 rd:5 01100 11" :ext :rv-i)
;;;;
;;;; in definsn's notation (src/core/isa.lisp: MSB first, name:width a
;;;; field, the field names riscv-opcodes' arg_lut.csv uses). DEFRVENC only
;;;; records it. The semantics, written from [RVUNPRIV], name the
;;;; instruction and take its encoding from that table:
;;;;
;;;;   (defrv add (:asm "add" rd rs1 rs2) (:doc "Add")
;;;;     (set-gpr rd (wrap 64 (+ (gpr rs1) (gpr rs2)))))
;;;;
;;;; is (definsn rv64 add "0000000 rs2:5 rs1:5 000 rd:5 01100 11" ...). So
;;;; an encoding cannot be mistyped, and the table holds every encoding of
;;;; the extensions read, also those without semantics yet: (rv64-encodings)
;;;; lists them, and tests/isa/rv64 counts how many have a DEFRV.

(in-package :isa.rv64)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *rv64-encodings* nil "((name encoding ext) ...), the last defined first")

  (defun rv64-encoding (name)
    "the encoding string of instruction NAME (from gen/opcodes.lisp)"
    (or (second (assoc name *rv64-encodings*))
        (error "no RISC-V encoding ~S in src/isa/rv64/gen (tools/rvgen reads only some extensions)" name)))

  (defun rv64-encodings ()
    "every encoding read: ((name encoding ext) ...) in the generated order"
    (reverse *rv64-encodings*)))

(defmacro defrvenc (name encoding &key ext)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *rv64-encodings* (cons (list ',name ,encoding ,ext)
                                  (remove ',name *rv64-encodings* :key #'first)))
     ',name))

(defmacro defrv (name &rest options-and-body)
  `(definsn rv64 ,name ,(rv64-encoding name) ,@options-and-body))
