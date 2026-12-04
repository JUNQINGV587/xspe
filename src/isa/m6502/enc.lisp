;;;; enc.lisp - the 6502 family as a host: run-time encoders made from the DEFOP encodings, and the emitter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A recompiler for a 6502 host writes instructions at run time
;;;; (docs/rec.md). As RV64's (src/isa/rv64/enc.lisp), the bytes come from
;;;; the one encoding the decoder reads, never from a second table:
;;;; DEFINE-M6502-ENCODERS makes, for each model and each instruction,
;;;;
;;;;   (mos6502-enc/lda-imm imm) -> the instruction word (opcode in the low byte)
;;;;
;;;; taking the encoding's fields in their order, each truncated to its
;;;; width, in the static subset. (m6502-emit code pos word n) writes the low
;;;; N bytes of a word (the instruction's length, M6502-MODE-LENGTH) into a
;;;; code buffer, little-endian [MCS6500] 3.4, and returns the next position.

(in-package :isa.m6502)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun m6502-encoder-name (model insn-name)
    "the encoder of INSN-NAME in MODEL (a keyword): MODEL-ENC/INSN-NAME"
    (intern (concatenate 'string (symbol-name model) "-ENC/" (symbol-name insn-name)) :isa.m6502)))

(defmacro define-m6502-encoders ()
  `(progn
     ,@(loop for m in (m6502-models)
             append (loop for i in (isa-insn-list (m6502-model-isa m))
                          collect `(defun ,(m6502-encoder-name m (insn-name i)) ,(mapcar #'first (insn-fields i))
                                     (declare ,@(mapcar (lambda (f) `(type (unsigned-byte 32) ,(first f)))
                                                        (insn-fields i)))
                                     (logior ,(insn-match i)
                                             ,@(mapcar (lambda (f)
                                                         `(ash (ldb (byte ,(third f) 0) ,(first f)) ,(second f)))
                                                       (insn-fields i))))))))

(define-m6502-encoders)

(defun m6502-emit (code pos word n)
  "write the low N bytes of WORD at POS of CODE, little-endian; -> POS + N"
  (declare (type (simple-array (unsigned-byte 8) (16384)) code)
           (type (unsigned-byte 32) pos) (type (unsigned-byte 64) word) (type (unsigned-byte 8) n))
  (dotimes (i n)
    (setf (aref code (+ pos i)) (ldb (byte 8 (* 8 i)) word)))
  (+ pos n))
