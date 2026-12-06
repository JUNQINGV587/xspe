;;;; defr700.lisp - the R700's microcode formats and enumerations: the registry gen/enc.lisp fills.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defr7format cf_word1 :fields ((pop_count 0 3) (cf_const 3 5) ...))
;;;;   (defr7enum cf_word1 (cf_inst) 0 cf_inst_nop "perform no operation.")
;;;;
;;;; A format is one 32-bit doubleword of an instruction [R700ISA] 10: a CF
;;;; instruction is two (CF_WORD0 and CF_WORD1, CF_ALU_WORD0 and 1,
;;;; CF_ALLOC_EXPORT_WORD0 and one of its WORD1s), an ALU instruction two
;;;; (ALU_WORD0 and ALU_WORD1_OP2 or OP3), a fetch instruction four
;;;; (WORD0, WORD1, WORD2 and a word of padding). Its fields are (name LSB
;;;; width). An enumeration value names a value of the fields the guide
;;;; prints together above it (SRC0_SEL and SRC1_SEL share theirs). tools/r7gen
;;;; reads both from the guide's chapter 10. The opcodes are the values of
;;;; the instruction fields (CF_INST, ALU_INST, VTX_INST, TEX_INST, MEM_OP),
;;;; numbered in the table's order (R700-OPCODES):
;;;;
;;;;   (r700-field FORMAT FIELD word)  a field of a doubleword, at compile-time positions

(in-package :isa.r700)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct (r700-format (:conc-name r7f-)) name fields)
  (defstruct (r700-enum (:conc-name r7e-)) format fields value name desc)
  (defstruct (r700-opcode (:conc-name r7o-)) name format field value index)
  (defvar *r700-formats* nil)
  (defvar *r700-enums* nil)
  (defvar *r700-opcodes* nil)
  (defun r700-formats () (reverse *r700-formats*))
  (defun r700-enums () (reverse *r700-enums*))
  (defun find-r700-format (name)
    (or (find (symbol-name name) *r700-formats* :key (lambda (f) (symbol-name (r7f-name f))) :test #'string=)
        (error "unknown R700 format ~S" name)))
  (defun r700-opcode-field-p (field)
    "an instruction field: its values are opcodes"
    (let ((s (symbol-name field)))
      (or (string= s "MEM_OP") (and (> (length s) 5) (string= (subseq s (- (length s) 5)) "_INST")))))
  (defun r700-opcodes ()
    "the opcodes: every value of an instruction field, in the table's order"
    (or *r700-opcodes*
        (setq *r700-opcodes*
              (let ((k -1))
                (loop for e in (r700-enums)
                      when (r700-opcode-field-p (first (r7e-fields e)))
                        collect (make-r700-opcode :name (r7e-name e) :format (r7e-format e)
                                                  :field (first (r7e-fields e)) :value (r7e-value e)
                                                  :index (incf k))))))))

(defmacro defr7format (name &key fields)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (make-r700-format :name ',name :fields ',fields) *r700-formats*)
     (setq *r700-opcodes* nil)
     ',name))

(defmacro defr7enum (format fields value name desc)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (make-r700-enum :format ',format :fields ',fields :value ,value :name ',name :desc ,desc) *r700-enums*)
     (setq *r700-opcodes* nil)
     ',name))

;; (r700-field cf_word1 cf_inst w): the field of a doubleword
(defmacro r700-field (format field word)
  (let ((f (or (assoc (symbol-name field) (r7f-fields (find-r700-format format)) :key #'symbol-name :test #'string=)
               (error "R700 format ~S has no field ~S" format field))))
    `(ldb (byte ,(third f) ,(second f)) ,word)))
