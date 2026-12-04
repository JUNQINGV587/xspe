;;;; enc.lisp - the 680x0 host role's encoders: an instruction's opcode words at run time, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (m68k-enc/NAME field ...) for each instruction of the table (gen/,
;;;; one per name: a name has one encoding in every model that has it),
;;;; the fields in the encoding's order (MSB first), -> the first two opcode
;;;; words as one 32-bit value (the second word 0 for a one-word
;;;; instruction). (m68k-insn-words NAME) is 1 or 2 (a constant), and
;;;; (m68k-emit16 code pos word) stores a word big-endian. The extension
;;;; words (immediates, displacements) follow, written by the caller, in
;;;; the order m68k-assemble (asm.lisp) gives them. Static-subset functions
;;;; (docs/isa.md, "Emitter").

(in-package :isa.m68k)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun m68k-encoder-name (insn-name)
    "the encoder of instruction INSN-NAME"
    (intern (concatenate 'string "M68K-ENC/" (symbol-name insn-name)) :isa.m68k))

  (defun m68k-insn-words (name)
    "the opcode words of instruction NAME: 1 or 2"
    (fifth (find name *m68k-encodings* :key #'first))))

(defmacro define-m68k-encoders ()
  (let ((done nil) (out nil))
    (dolist (m (m68k-models))
      (dolist (i (isa-insn-list (m68k-model-isa m)))
        (unless (member (insn-name i) done)
          (push (insn-name i) done)
          (push `(defun ,(m68k-encoder-name (insn-name i)) ,(mapcar #'first (insn-fields i))
                   (declare ,@(mapcar (lambda (f) `(type (unsigned-byte 32) ,(first f))) (insn-fields i)))
                   (logior ,(insn-match i)
                           ,@(mapcar (lambda (f) `(ash (ldb (byte ,(third f) 0) ,(first f)) ,(second f)))
                                     (insn-fields i))))
                out))))
    `(progn ,@(nreverse out))))

(define-m68k-encoders)

(defun m68k-emit16 (code pos word)
  "write WORD at POS of CODE, big-endian; -> POS + 2"
  (declare (type (simple-array (unsigned-byte 8) (16384)) code)
           (type (unsigned-byte 32) pos) (type (unsigned-byte 16) word))
  (setf (aref code pos) (ldb (byte 8 8) word)
        (aref code (+ pos 1)) (ldb (byte 8 0) word))
  (+ pos 2))
