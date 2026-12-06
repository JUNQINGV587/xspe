;;;; decode.lisp - the R700 decoders: a CF instruction's format and opcode, an ALU instruction's, a fetch's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;;   (r700-cf-kind w1)       a CF instruction's format by its second doubleword: 0 CF_WORD, 1 CF_ALU,
;;;;                           2 CF_ALLOC_EXPORT, -1 a value no format has
;;;;   (r700-cf-op w1)         its opcode's index (R700-OPCODES), or -1
;;;;   (r700-alu-op3-p w1)     an ALU instruction of three sources (ALU_WORD1_OP3)
;;;;   (r700-alu-op w1)        its opcode's index, or -1
;;;;   (r700-fetch-op w0 vtx)  a fetch's opcode index: in a vertex-fetch clause (VTX 1) by VTX_INST, and for
;;;;                           VTX_INST_MEM by MEM_OP; in a texture-fetch clause (VTX 0) by TEX_INST
;;;;   (r700-say-op index)     the opcode's name
;;;;
;;;; The three CF formats put their CF_INST at different bits ([29:23] for
;;;; CF_WORD1 and CF_ALLOC_EXPORT_WORD1, [29:26] for CF_ALU_WORD1) with
;;;; values that no two formats share there; the decoder takes the format
;;;; whose field holds one of its own values, and the macro checks at
;;;; compile time that no word matches two. An ALU_WORD1 is OP2 when the top
;;;; three bits of its 11-bit ALU_INST are zero ([R700ISA] 10.2, ALU_WORD1_OP2:
;;;; "The top three bits of this field must be zero"), else OP3. A memory
;;;; fetch (VTX_INST_MEM) reads, writes or reads the local data share by
;;;; MEM_OP: MEM_RD_WORD0's values 0-2, MEM_DSW's 4 (MEM_OP_LOCAL_DS_WRITE),
;;;; MEM_DSR's 5 (MEM_OP_LOCAL_DS_READ) (10.5, 10.6).

(in-package :isa.r700)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun r700-field-of (format field)
    "(lsb width) of FIELD of FORMAT"
    (let ((f (assoc (symbol-name field) (r7f-fields (find-r700-format format)) :key #'symbol-name :test #'string=)))
      (unless f (error "R700 format ~S has no field ~S" format field))
      (list (second f) (third f))))

  (defun r700-ops-of (format &optional field)
    "the opcodes of FORMAT (of its FIELD): ((value . index) ...)"
    (loop for o in (r700-opcodes)
          when (and (string= (symbol-name (r7o-format o)) (symbol-name format))
                    (or (null field) (string= (symbol-name (r7o-field o)) (symbol-name field))))
            collect (cons (r7o-value o) (r7o-index o))))

  (defparameter *r700-cf-kinds* '((cf_word1 . 0) (cf_alu_word1 . 1) (cf_alloc_export_word1 . 2))
    "the CF formats' second doublewords and their kinds")

  (defun r700-cf-kind-of (w1)
    "the kinds whose CF_INST holds one of their values in W1 (compile time)"
    (loop for (fmt . kind) in *r700-cf-kinds*
          for (lsb w) = (r700-field-of fmt 'cf_inst)
          when (assoc (ldb (byte w lsb) w1) (r700-ops-of fmt 'cf_inst)) collect kind)))

(defmacro define-r700-decoders ()
  ;; no word of bits [29:23] two CF formats take
  (dotimes (v 128)
    (let ((kinds (r700-cf-kind-of (ash v 23))))
      (when (> (length kinds) 1)
        (error "R700 CF_INST bits [29:23] = ~D match the formats ~S" v kinds))))
  (flet ((cf-case (fmt)
           (destructuring-bind (lsb w) (r700-field-of fmt 'cf_inst)
             `(case (ldb (byte ,w ,lsb) w1)
                ,@(mapcar (lambda (p) `(,(car p) ,(cdr p))) (r700-ops-of fmt 'cf_inst))
                (t -1))))
         (cf-test (fmt)
           (destructuring-bind (lsb w) (r700-field-of fmt 'cf_inst)
             `(case (ldb (byte ,w ,lsb) w1) (,(mapcar #'car (r700-ops-of fmt 'cf_inst)) t) (t nil))))
         (ops-case (fmt field var)
           (destructuring-bind (lsb w) (r700-field-of fmt field)
             `(case (ldb (byte ,w ,lsb) ,var)
                ,@(mapcar (lambda (p) `(,(car p) ,(cdr p))) (r700-ops-of fmt field))
                (t -1)))))
    `(progn
       (defun r700-cf-kind (w1)
         (declare (type (unsigned-byte 32) w1))
         (cond (,(cf-test 'cf_alu_word1) 1)
               (,(cf-test 'cf_alloc_export_word1) 2)
               (,(cf-test 'cf_word1) 0)
               (t -1)))
       (defun r700-cf-op (w1)
         (declare (type (unsigned-byte 32) w1))
         (case (r700-cf-kind w1)
           (0 ,(cf-case 'cf_word1))
           (1 ,(cf-case 'cf_alu_word1))
           (2 ,(cf-case 'cf_alloc_export_word1))
           (t -1)))
       (defun r700-alu-op3-p (w1)
         (declare (type (unsigned-byte 32) w1))
         (/= (ldb (byte 3 15) w1) 0))
       (defun r700-alu-op (w1)
         (declare (type (unsigned-byte 32) w1))
         (if (r700-alu-op3-p w1)
             ,(ops-case 'alu_word1_op3 'alu_inst 'w1)
             ,(ops-case 'alu_word1_op2_v2 'alu_inst 'w1)))
       (defun r700-fetch-op (w0 vtx)
         (declare (type (unsigned-byte 32) w0) (type (unsigned-byte 1) vtx))
         (if (= vtx 0)
             ,(ops-case 'tex_word0 'tex_inst 'w0)
             (let ((op ,(ops-case 'vtx_word0 'vtx_inst 'w0)))
               (if (= (r700-field vtx_word0 vtx_inst w0) 2)
                   (case (r700-field mem_rd_word0 mem_op w0)
                     ((0 1 2) ,(ops-case 'mem_rd_word0 'mem_op 'w0))
                     (4 ,(cdr (assoc 4 (r700-ops-of 'mem_dsw_word0 'mem_op))))
                     (5 ,(cdr (assoc 5 (r700-ops-of 'mem_dsr_word0 'mem_op))))
                     (t -1))
                   op))))
       ;; the opcode's name (one string per opcode)
       (defun r700-say-op (index)
         (declare (type (signed-byte 32) index))
         (case index
           ,@(mapcar (lambda (o) `(,(r7o-index o) (host-write-string ,(string-downcase (symbol-name (r7o-name o))))))
                     (r700-opcodes))
           (t (host-write-string "?")))
         nil))))

(declaim (notinline r700-say-op))
(define-r700-decoders)
