;;;; asm.lisp - a compile-time 6502 assembler made from the DEFOP table and the DEFINSN encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A program is a list: a symbol is a label, an integer a raw byte, and a
;;;; list (mnemonic mode operand...) an instruction of the model, its mode
;;;; one of defop.lisp's (:imm :zp :zpx :abs :rel :zprel ...) and its
;;;; operands those of the mode (*M6502-MODES*: imm, zp, addr, rel; zp then
;;;; rel for :zprel), for example
;;;;
;;;;   ((ldx :imm 10) top (dex :imp) (bne :rel top) (sta :abs #x0200))
;;;;
;;;; An address operand (:abs, JSR, JMP) may be a label. A :rel operand is
;;;; a label or an address; the offset from the next
;;;; instruction must fit a signed byte. Each value must fit its field: the
;;;; assembler refuses what the encoding cannot hold, and an instruction the
;;;; model does not have (an undocumented opcode on the 65C02, BBR on the
;;;; SY65C02). The bytes are ISA-ENCODE's (src/core/isa.lisp) over the
;;;; model's DEFINSN encoding, the one the decoder reads. Compile-time code
;;;; (full CL).

(in-package :isa.m6502)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun m6502-asm-op (model mnemonic mode)
    "MODEL's entry of MNEMONIC in MODE"
    (or (find-if (lambda (o) (and (string-equal (symbol-name (m6502-op-mnemonic o)) mnemonic)
                                  (eq (m6502-op-mode o) mode)
                                  (member model (m6502-op-models o))))
                 (m6502-ops))
        (error "m6502-assemble: ~(~A~) has no ~A ~S" model mnemonic mode)))

  (defun m6502-asm-bytes (model op fields)
    "the bytes of OP (an entry of MODEL) with the field plist FIELDS"
    (let ((word (apply #'isa-encode (m6502-model-isa model) (m6502-op-name op) fields)))
      (loop for i below (m6502-mode-length (m6502-op-mode op)) collect (ldb (byte 8 (* 8 i)) word))))

  (defun m6502-asm-fields (op operands pc labels)
    "the field plist of OP with OPERANDS at address PC"
    (let ((names (m6502-mode-operands (m6502-op-mode op))) (fields nil))
      (unless (= (length names) (length operands))
        (error "m6502-assemble: ~A ~S takes ~D operands" (m6502-op-mnemonic op) (m6502-op-mode op)
               (length names)))
      (loop for f in names for v in operands
            do (let ((x (if (eq f 'rel)
                            (let* ((target (if (symbolp v)
                                               (or (cdr (assoc v labels)) (error "m6502-assemble: no label ~S" v))
                                               v))
                                   (d (- target (+ pc (m6502-mode-length (m6502-op-mode op))))))
                              (unless (<= -128 d 127)
                                (error "m6502-assemble: the branch to ~S is ~D bytes away" v d))
                              (ldb (byte 8 0) d))
                            (let ((w (if (eq f 'addr) 16 8))
                                  (v (if (and (eq f 'addr) (symbolp v))
                                         (or (cdr (assoc v labels)) (error "m6502-assemble: no label ~S" v))
                                         v)))
                              (unless (and (integerp v) (<= 0 v (1- (ash 1 w))))
                                (error "m6502-assemble: ~A ~S does not fit ~D bits" f v w))
                              v))))
                 (setq fields (list* (intern (symbol-name f) :keyword) x fields))))
      fields))

  (defun m6502-assemble (model program origin)
    "the bytes of PROGRAM for MODEL (a keyword) placed at ORIGIN"
    (let ((labels nil) (pc origin) (bytes nil))
      (flet ((len (x) (if (integerp x) 1
                          (m6502-mode-length (m6502-op-mode (m6502-asm-op model (symbol-name (first x)) (second x)))))))
        (dolist (x program)
          (if (and x (symbolp x)) (push (cons x pc) labels) (incf pc (len x))))
        (setq pc origin)
        (dolist (x program (nreverse bytes))
          (cond ((and x (symbolp x)))
                ((integerp x)
                 (unless (<= 0 x 255) (error "m6502-assemble: the byte ~S" x))
                 (push x bytes) (incf pc))
                (t (let* ((op (m6502-asm-op model (symbol-name (first x)) (second x)))
                          (b (m6502-asm-bytes model op (m6502-asm-fields op (cddr x) pc labels))))
                     (dolist (y b) (push y bytes))
                     (incf pc (length b)))))))))

  (defun m6502-load-program (model program origin)
    "assemble PROGRAM for MODEL at ORIGIN into memory; -> the address after it"
    (let ((at origin))
      (dolist (b (m6502-assemble model program origin) at)
        (mem-write 8 at b)
        (setq at (+ at 1))))))
