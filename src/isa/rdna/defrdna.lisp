;;;; defrdna.lisp - RDNA's encoding families (DEFRDNAFMT) and its opcode table (DEFRDNAENC).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; RDNA's instructions are not one fixed-width word: a family (a
;;;; "microcode format", [RDNA2ISA] chapter 13) is one dword (SOP2, VOP1 ...)
;;;; or two (SMEM, VOP3, DS, the memory formats, EXP), possibly followed by
;;;; a literal, a DPP or SDWA dword, or MIMG's extra address dwords. So the
;;;; description is two tables, both read at compile time:
;;;;
;;;;   (defrdnafmt sop2 32 "10 op:7 sdst:7 ssrc1:8 ssrc0:8" :section "13.1.1")
;;;;
;;;; a family: its width (32 or 64) and its fields in definsn's notation
;;;; (src/core/isa.lisp: MSB first, 0/1 fixed bits, . a bit not decoded,
;;;; name:width a field; a 64-bit family is written as one 64-bit string,
;;;; the second dword first, as the guide numbers bits 63-0). Field names
;;;; are the guide's, lower case, with - for _. :ext t marks a dword that
;;;; follows another family's (DPP, SDWA) rather than starting an
;;;; instruction. Hand-written from the guide's tables (formats.lisp).
;;;;
;;;;   (defrdnaenc s_add_u32 sop2 0)
;;;;
;;;; one instruction: its family and opcode (the guide's opcode tables). The
;;;; opcode table is meant to be generated from AMD's specification into
;;;; gen/opcodes.lisp, as gen/ files are elsewhere (docs/isa.md,
;;;; "Generating from a specification"): by a gfx10 variant of the PS4's
;;;; tools/gcngen, or from AMD's machine-readable ISA XML. Until then it is
;;;; empty and every instruction decodes to its family only.
;;;;
;;;; At compile time (rdna-format 'sop2) is (name width encoding mask match
;;;; fields ext section), with MASK/MATCH the fixed bits and FIELDS ((name
;;;; lsb width) ...) as parse-encoding gives them; (rdna-encoding 's_add_u32)
;;;; is the family's string with the opcode's bits fixed. At run time
;;;; (rdna-field fmt name word) extracts a field of an instruction (WORD its
;;;; dwords, the first in the low 32 bits), and DEFINE-RDNA-CLASSIFIER makes
;;;; the function that tells the family of a first dword.

(in-package :isa.rdna)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *rdna-formats* nil "((name width encoding mask match fields ext section) ...), the last defined first")
  (defvar *rdna-encodings* nil "((name format opcode) ...), the last defined first")

  (defun rdna-formats ()
    "every family in definition order"
    (reverse *rdna-formats*))

  (defun rdna-format (name)
    (or (assoc name *rdna-formats* :test #'string=)
        (error "no RDNA format ~S (formats.lisp)" name)))

  (defun rdna-format-index (name)
    "the family's number: its position in definition order (RDNA-FORMAT-OF's result)"
    (position (first (rdna-format name)) (rdna-formats) :key #'first))

  (defun rdna-format-fields (name)
    "((field lsb width) ...) of family NAME, LSB-0 over its 32 or 64 bits"
    (sixth (rdna-format name)))

  (defun rdna-field-spec (fmt field)
    (or (assoc field (rdna-format-fields fmt) :test #'string=)
        (error "RDNA format ~S has no field ~S" fmt field)))

  (defun rdna-encodings ()
    "every instruction of the opcode table: ((name format opcode) ...) in definition order"
    (reverse *rdna-encodings*))

  (defun rdna-encoding (name)
    "instruction NAME's encoding string: its family's with OP (and OP-HI, the
     opcode's high bits where the family splits it) fixed to its opcode"
    (destructuring-bind (iname fmt op)
        (or (assoc name *rdna-encodings* :test #'string=)
            (error "no RDNA instruction ~S in the opcode table (gen/opcodes.lisp)" name))
      (declare (ignore iname))
      (let* ((f (rdna-format fmt)) (enc (third f))
             (low (rdna-field-spec fmt 'op)) (lw (third low))
             (hi (assoc 'op-hi (sixth f) :test #'string=)))
        (flet ((bits (v w) (format nil "~v,'0B" w v))
               (subst-field (s name value w)
                 (let* ((tok (format nil "~(~A~):~D" name w)) (at (search tok s)))
                   (concatenate 'string (subseq s 0 at) value (subseq s (+ at (length tok)))))))
          (when (>= op (ash 1 (+ lw (if hi (third hi) 0))))
            (error "RDNA opcode ~D of ~S does not fit ~S's opcode field" op name fmt))
          (let ((s (subst-field enc 'op (bits (ldb (byte lw 0) op) lw) lw)))
            (if hi
                (subst-field s 'op-hi (bits (ash op (- lw)) (third hi)) (third hi))
                s)))))))

(defmacro defrdnafmt (name width encoding &key ext section doc)
  (declare (ignore doc))
  (multiple-value-bind (mask match fields) (parse-encoding encoding width)
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *rdna-formats* (cons (list ',name ,width ,encoding ,mask ,match ',fields ,ext ,section)
                                  (remove ',name *rdna-formats* :key #'first)))
       ',name)))

(defmacro defrdnaenc (name format opcode)
  (rdna-format format)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *rdna-encodings* (cons (list ',name ',format ,opcode)
                                  (remove ',name *rdna-encodings* :key #'first)))
     ',name))

;; (rdna-field fmt name word): field NAME of family FMT in WORD (an
;; instruction's dwords, the first in bits 31-0)
(defmacro rdna-field (fmt name word)
  (destructuring-bind (field lsb width) (rdna-field-spec fmt name)
    (declare (ignore field))
    `(bit-field ,word ,lsb ,width)))

;; (define-rdna-classifier fn dwords): (FN dword) -> the family
;; (RDNA-FORMAT-INDEX) whose fixed bits the first dword DWORD has, or -1;
;; (DWORDS index) -> that family's width in dwords (1 or 2; 0 for -1). The
;; families' fixed bits are all in the first dword; where they overlap
;; (SOP2's "10" holds SOPK, SOP1, SOPC and SOPP; VOP2's "0" holds VOP1 and
;; VOPC) the one with more fixed bits wins, as the guide's opcode tables
;; leave those opcodes to them. Extension dwords (:ext) and VOP3B (VOP3A's
;; encoding with another layout, chosen by opcode) are not candidates.
(defmacro define-rdna-classifier (fn dwords)
  (let ((cands nil))
    (dolist (f (rdna-formats))
      (destructuring-bind (name width encoding mask match fields ext section) f
        (declare (ignore encoding fields section))
        (unless (or ext (string= name 'vop3b))
          (push (list (rdna-format-index name) (ldb (byte 32 0) mask) (ldb (byte 32 0) match) width)
                cands))))
    (setq cands (stable-sort (reverse cands) #'> :key (lambda (c) (logcount (second c)))))
    `(progn
       (defun ,fn (dword)
         (declare (type (unsigned-byte 32) dword))
         (cond ,@(mapcar (lambda (c) `((= (logand dword ,(second c)) ,(third c)) ,(first c))) cands)
               (t -1)))
       (defun ,dwords (index)
         (declare (type (signed-byte 32) index))
         (case index
           ,@(mapcar (lambda (c) `(,(first c) ,(floor (fourth c) 32))) cands)
           (t 0))))))
