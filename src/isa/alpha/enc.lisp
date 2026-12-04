;;;; enc.lisp - the Alpha host role's encoders: an instruction word at run time, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (alpha-enc/NAME field ...) for each instruction of the table (gen/; a
;;;; name has one encoding in every model that has it), the fields in the
;;;; encoding's order (MSB first), -> the 32-bit word: (alpha-enc/addq.i ra
;;;; lit rc), (alpha-enc/ldq ra rb disp). A field's value is cut to its
;;;; width, so a negative displacement is its two's complement.
;;;; (alpha-emit32 code pos word) stores a word little-endian, the only
;;;; byte order of the Alpha's instructions [AAH] *(unverified)*. A
;;;; literal pool and branch fix-ups are the caller's, as alpha-assemble
;;;; (asm.lisp) places them. Static-subset functions (docs/isa.md,
;;;; "Emitter").

(in-package :isa.alpha)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun alpha-encoder-name (insn-name)
    "the encoder of instruction INSN-NAME"
    (intern (concatenate 'string "ALPHA-ENC/" (symbol-name insn-name)) :isa.alpha)))

(defmacro define-alpha-encoders ()
  (let ((done nil) (out nil))
    (dolist (m (alpha-models))
      (dolist (i (isa-insn-list (alpha-model-isa m)))
        (unless (member (insn-name i) done)
          (push (insn-name i) done)
          (push `(defun ,(alpha-encoder-name (insn-name i)) ,(mapcar #'first (insn-fields i))
                   (declare ,@(mapcar (lambda (f) `(type (signed-byte 64) ,(first f))) (insn-fields i)))
                   (logior ,(insn-match i)
                           ,@(mapcar (lambda (f) `(ash (ldb (byte ,(third f) 0) ,(first f)) ,(second f)))
                                     (insn-fields i))))
                out))))
    `(progn ,@(nreverse out))))

(define-alpha-encoders)

(defun alpha-emit32 (code pos word)
  "write WORD at POS of CODE, little-endian; -> POS + 4"
  (declare (type (simple-array (unsigned-byte 8) (16384)) code)
           (type (unsigned-byte 32) pos) (type (unsigned-byte 32) word))
  (setf (aref code pos) (ldb (byte 8 0) word)
        (aref code (+ pos 1)) (ldb (byte 8 8) word)
        (aref code (+ pos 2)) (ldb (byte 8 16) word)
        (aref code (+ pos 3)) (ldb (byte 8 24) word))
  (+ pos 4))
