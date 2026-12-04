;;;; enc.lisp - the run-time encoders (src/isa/m6502/enc.lisp) against the opcode table, every instruction of every model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each encoder is called with imm $12, zp $34, addr $5678, rel $9A and
;;;; its bytes emitted; they must be the opcode of the DEFOP table and the
;;;; operand bytes the mode puts after it, little-endian [MCS6500] 3.4:
;;;; imm, zp or rel one byte, addr two (low first), zp then rel for
;;;; :zprel [R65C02]. Some lines are printed to read: LDA #$12 is A9 12,
;;;; JMP $5678 4C 78 56 [MCS6500] appendix A. Test m6502_enc.

(in-package :isa.m6502)

(defvar *code* (make-array 16384 :element-type '(unsigned-byte 8) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 8) (16384)) *code*))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun enc-expected (o)
    "the bytes of entry O with the sample operands, from its opcode and mode"
    (cons (m6502-op-opcode o)
          (ecase (m6502-op-mode o)
            ((:imp :acc) nil)
            (:imm '(#x12))
            ((:zp :zpx :zpy :indx :indy :zpi) '(#x34))
            (:rel '(#x9A))
            ((:abs :absx :absy :ind :absxi) '(#x78 #x56))
            (:zprel '(#x34 #x9A)))))

  (defun enc-args (i)
    (mapcar (lambda (f) (ecase (intern (symbol-name (first f)) :keyword)
                          (:imm #x12) (:zp #x34) (:addr #x5678) (:rel #x9A)))
            (insn-fields i))))

(defmacro check-encoders ()
  `(progn
     ,@(loop for m in (m6502-models)
             collect `(let ((bad 0))
                        (declare (type (unsigned-byte 32) bad))
                        ,@(loop for o in (m6502-model-opcodes m)
                                for i = (find-insn (m6502-model-isa m) (m6502-op-name o))
                                for want = (enc-expected o)
                                collect `(let ((end (m6502-emit *code* 0 (,(m6502-encoder-name m (m6502-op-name o))
                                                                          ,@(enc-args i))
                                                                ,(length want))))
                                           (declare (ignorable end))
                                           (unless (and ,@(loop for b in want for k from 0
                                                                collect `(= (aref *code* ,k) ,b)))
                                             (setq bad (+ bad 1))
                                             (host-write-string ,(format nil "~(~A ~A~) differs" m (m6502-op-name o)))
                                             (host-newline))
                                           ,@(when (member (m6502-op-name o) '(lda-imm jmp-abs sta-indy bne-rel bbr0-zprel))
                                               `((host-write-string ,(format nil "~(~A ~A~):" m (m6502-op-name o)))
                                                 (dotimes (k end) (host-write-string " ") (host-write-hex (aref *code* k) 2))
                                                 (host-newline)))))
                        (host-write-string ,(format nil "~(~A~): ~D encoders, " m (length (m6502-model-opcodes m))))
                        (host-write-dec bad)
                        (host-write-string " differ")
                        (host-newline)))))

(define-entry main "main" ()
  (check-encoders))

#-ctil (main)
