;;;; enc.lisp - RV64 as a host: run-time encoders made from the DEFRV encodings, and the emitter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A recompiler for an RV64 host writes instruction words at run time
;;;; (docs/rec.md). As with x86-emit (src/isa/x86/enc.lisp), the bytes come
;;;; from the one encoding the decoder also reads, never from a second
;;;; table: DEFINE-RV64-ENCODERS makes, for each instruction with semantics,
;;;;
;;;;   (rv64-enc/add rd rs1 rs2) -> the 32-bit word
;;;;
;;;; taking the encoding's fields in their order (MSB first), each truncated
;;;; to its width, in the static subset (ctil lowers them to a few shifts and
;;;; ors). (rv64-emit32 code pos word) writes a word little-endian into a
;;;; code buffer and returns the next position. The test tests/isa/rv64
;;;; checks the words against an independent assembler's and decodes them.

(in-package :isa.rv64)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rv64-encoder-name (insn-name)
    (intern (concatenate 'string "RV64-ENC/" (symbol-name insn-name)) :isa.rv64)))

(defmacro define-rv64-encoders ()
  `(progn
     ,@(loop for i in (isa-insn-list 'rv64)
             collect `(defun ,(rv64-encoder-name (insn-name i)) ,(mapcar #'first (insn-fields i))
                        (declare ,@(mapcar (lambda (f) `(type (unsigned-byte 64) ,(first f))) (insn-fields i)))
                        (logior ,(insn-match i)
                                ,@(mapcar (lambda (f)
                                            `(ash (ldb (byte ,(third f) 0) ,(first f)) ,(second f)))
                                          (insn-fields i)))))))

(define-rv64-encoders)

(defun rv64-emit32 (code pos word)
  "write WORD at POS of CODE, little-endian ([RVUNPRIV] 1.5: instructions
   are stored as little-endian parcels); -> POS + 4"
  (declare (type (simple-array (unsigned-byte 8) (16384)) code)
           (type (unsigned-byte 32) pos word))
  (dotimes (i 4)
    (setf (aref code (+ pos i)) (ldb (byte 8 (* 8 i)) word)))
  (+ pos 4))
