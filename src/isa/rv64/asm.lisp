;;;; asm.lisp - a compile-time RV64 assembler built from the DEFRV records.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A program is a list: a symbol is a label, an integer a raw word, and a
;;;; list (mnemonic operand...) an instruction, its operands in the order of
;;;; its :asm spec (rv64i.lisp), for example
;;;;   ((addi 1 0 10) top (add 2 2 1) (addi 1 1 -1) (bne 1 0 top))
;;;; :asm spec items: a field name takes the operand as the field's value
;;;; (registers by number); (simm f) a signed immediate in field f;
;;;; (s-off hi lo) an S-type offset split in two fields; (b-rel hi lo) a
;;;; branch target, a label or a byte offset from the branch. Each value
;;;; must fit its field: the assembler refuses what the encoding cannot hold.
;;;;
;;;; The words come from ISA-ENCODE (src/core/isa.lisp) over the same
;;;; encodings the decoder uses. All of this is compile-time code (full CL).

(in-package :isa.rv64)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun rv64-asm-insn (mnemonic)
    (or (find-if (lambda (i) (and (insn-asm i) (string-equal (car (insn-asm i)) mnemonic)))
                 (isa-insn-list 'rv64))
        (error "rv64-assemble: no instruction ~A with semantics" mnemonic)))

  (defun rv64-signed (v bits what)
    "V as a BITS-bit two's complement field, or an error"
    (unless (and (integerp v) (<= (- (ash 1 (1- bits))) v (1- (ash 1 (1- bits)))))
      (error "rv64-assemble: ~A ~S does not fit ~D signed bits" what v bits))
    (ldb (byte bits 0) v))

  (defun rv64-asm-fields (insn operands pc labels)
    "the field plist of INSN with OPERANDS at address PC"
    (let ((spec (cdr (insn-asm insn))) (fields nil))
      (unless (= (length spec) (length operands))
        (error "rv64-assemble: ~A takes ~D operands" (car (insn-asm insn)) (length spec)))
      (loop for s in spec for v in operands
            do (flet ((put (f x) (setq fields (list* (intern (symbol-name f) :keyword) x fields))))
                 (cond
                   ((symbolp s)
                    (let ((w (third (find s (insn-fields insn) :key #'first))))
                      (unless (and (integerp v) (<= 0 v (1- (ash 1 w))))
                        (error "rv64-assemble: ~A ~S does not fit ~D bits" s v w))
                      (put s v)))
                   ((eq (car s) 'simm)
                    (let ((w (third (find (second s) (insn-fields insn) :key #'first))))
                      (put (second s) (rv64-signed v w "immediate"))))
                   ((eq (car s) 's-off)
                    (let ((x (rv64-signed v 12 "offset")))
                      (put (second s) (ldb (byte 7 5) x))
                      (put (third s) (ldb (byte 5 0) x))))
                   ((eq (car s) 'b-rel)
                    (let* ((target (if (symbolp v)
                                       (or (cdr (assoc v labels)) (error "rv64-assemble: no label ~S" v))
                                       (+ pc v)))
                           (x (rv64-signed (- target pc) 13 "branch offset")))
                      (when (oddp x) (error "rv64-assemble: odd branch offset ~S" v))
                      ;; imm[12|10:5] in hi, imm[4:1|11] in lo ([RVUNPRIV] 2.3)
                      (put (second s) (logior (ash (ldb (byte 1 12) x) 6) (ldb (byte 6 5) x)))
                      (put (third s) (logior (ash (ldb (byte 4 1) x) 1) (ldb (byte 1 11) x)))))
                   (t (error "rv64-assemble: bad :asm item ~S" s)))))
      fields))

  (defun rv64-assemble (program origin)
    "the 32-bit words of PROGRAM placed at ORIGIN"
    (let ((labels nil) (pc origin) (words nil))
      (dolist (x program)
        (if (and x (symbolp x)) (push (cons x pc) labels) (incf pc 4)))
      (setq pc origin)
      (dolist (x program (nreverse words))
        (cond ((and x (symbolp x)))
              ((integerp x) (push x words) (incf pc 4))
              (t (let ((insn (rv64-asm-insn (symbol-name (car x)))))
                   (push (apply #'isa-encode 'rv64 (insn-name insn)
                                (rv64-asm-fields insn (cdr x) pc labels))
                         words)
                   (incf pc 4)))))))

  (defun rv64-load-program (program origin)
    "assemble PROGRAM at ORIGIN into guest memory (little-endian words); ->
     the address after it"
    (let ((at origin))
      (dolist (w (rv64-assemble program origin) at)
        (rv-store 32 at w)
        (setq at (+ at 4))))))
