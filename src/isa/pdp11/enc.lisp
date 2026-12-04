;;;; enc.lisp - the PDP-11 host role's encoders: an instruction word at run time, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (pdp11-enc/NAME field ...) for each instruction of the table (gen/; a
;;;; name has one encoding in every model that has it), the fields in the
;;;; encoding's order (MSB first), -> the 16-bit word. An operand's words
;;;; (an index, an immediate, an address: modes 27, 37, 6x, 7x) follow the
;;;; instruction word, the source's before the destination's, as
;;;; pdp11-assemble (asm.lisp) places them; (pdp11-enc-spec mode reg) is an
;;;; operand field. (pdp11-emit16 code pos word) stores a word
;;;; little-endian. Static-subset functions (docs/isa.md, "Emitter").

(in-package :isa.pdp11)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pdp11-encoder-name (insn-name)
    "the encoder of instruction INSN-NAME"
    (intern (concatenate 'string "PDP11-ENC/" (symbol-name insn-name)) :isa.pdp11)))

(defmacro define-pdp11-encoders ()
  (let ((done nil) (out nil))
    (dolist (m (pdp11-models))
      (dolist (i (isa-insn-list (pdp11-model-isa m)))
        (unless (member (insn-name i) done)
          (push (insn-name i) done)
          (push `(defun ,(pdp11-encoder-name (insn-name i)) ,(mapcar #'first (insn-fields i))
                   (declare ,@(mapcar (lambda (f) `(type (unsigned-byte 32) ,(first f))) (insn-fields i)))
                   (logior ,(insn-match i)
                           ,@(mapcar (lambda (f) `(ash (ldb (byte ,(third f) 0) ,(first f)) ,(second f)))
                                     (insn-fields i))))
                out))))
    `(progn ,@(nreverse out))))

(define-pdp11-encoders)

(defun pdp11-enc-spec (mode reg)
  "an operand field: MODE (0-7) in bits 5-3, register REG in bits 2-0"
  (declare (type (unsigned-byte 3) mode reg))
  (logior (ash mode 3) reg))

(defun pdp11-emit16 (code pos word)
  "write WORD at POS of CODE, little-endian; -> POS + 2"
  (declare (type (simple-array (unsigned-byte 8) (16384)) code)
           (type (unsigned-byte 32) pos) (type (unsigned-byte 16) word))
  (setf (aref code pos) (ldb (byte 8 0) word)
        (aref code (+ pos 1)) (ldb (byte 8 8) word))
  (+ pos 2))
