;;;; defgcn.lisp - GCN microcode formats and opcodes: the registry gen/enc.lisp fills, a decoder.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (defgcnformat sop2 :width 32 :encoding (30 2 2) :fields ((ssrc0 0 8) ...))
;;;;   (defgcnop s_add_u32 sop2 0 "D.u = S0.u + S1.u. SCC = carry out.")
;;;;
;;;; A format is an instruction word (32 or 64 bits) whose ENCODING field
;;;; (position, width, value) says which format it is; its fields are (name
;;;; LSB width), LSB-0, a 64-bit format's second dword at bits 32-63. An
;;;; opcode is its format's OP field's value, with the guide's description
;;;; (AMD, "Sea Islands Series Instruction Set Architecture", Revision 1.3,
;;;; chapter 13 [AMDCI]; tools/gcngen reads it). Semantics are read from
;;;; the descriptions in a later step (README.md); here the encodings:
;;;;
;;;;   (gcn-field FORMAT FIELD word)  a field of a word, at compile-time positions
;;;;   (gcn-decode lo hi)  the opcode index of the instruction whose dwords are
;;;;                       LO and HI (HI is read only by 64-bit formats), or -1
;;;;   (gcn-insn-size lo)  its size in dwords before a literal: 1 or 2
;;;;
;;;; A generation is a family of formats (gfx7 here, src/isa/gcn); RDNA's
;;;; (gfx10) is another ISA (src/isa/rdna) with its own generated formats from
;;;; its own guide (tools/gcngen --family), the same forms.

(in-package :isa.gcn)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct (gcn-format (:conc-name gcnf-)) name width encoding fields (index 0))
  (defstruct (gcn-op (:conc-name gcno-)) name format opcode desc (index 0))
  (defvar *gcn-formats* nil)
  (defvar *gcn-ops* nil)
  (defun gcn-format-list () (reverse *gcn-formats*))
  (defun gcn-op-list () (reverse *gcn-ops*))
  (defun find-gcn-op (name)
    "the opcode NAME (its first encoding), or nil"
    (find (string-downcase (string name)) (gcn-op-list) :key (lambda (o) (string-downcase (symbol-name (gcno-name o))))
          :test #'string=))
  (defun gcn-op-format-name (index)
    "the format name (a lowercase string) of opcode INDEX"
    (string-downcase (symbol-name (gcno-format (nth index (gcn-op-list))))))
  (defun find-gcn-format (name)
    (or (find (symbol-name name) *gcn-formats* :key (lambda (f) (symbol-name (gcnf-name f))) :test #'string=)
        (error "unknown GCN format ~S" name))))

(defmacro defgcnformat (name &key width encoding fields)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (make-gcn-format :name ',name :width ,width :encoding ',encoding :fields ',fields
                            :index (length *gcn-formats*))
           *gcn-formats*)
     ',name))

(defmacro defgcnop (name format opcode desc)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (push (make-gcn-op :name ',name :format ',format :opcode ,opcode :desc ,desc :index (length *gcn-ops*))
           *gcn-ops*)
     ',name))

;; (gcn-field sop2 ssrc0 word): the field, from the 64-bit word of a 64-bit format
(defmacro gcn-field (format field word)
  (let ((f (or (assoc (symbol-name field) (gcnf-fields (find-gcn-format format))
                      :key #'symbol-name :test #'string=)
               (error "GCN format ~S has no field ~S" format field))))
    `(ldb (byte ,(third f) ,(second f)) ,word)))
