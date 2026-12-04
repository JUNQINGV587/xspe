;;;; enc.lisp - the SuperH host role's encoders: an instruction word at run time, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (sh-enc/NAME field ...) for each instruction of the table (gen/; a
;;;; name has one encoding in every model that has it), the fields in the
;;;; encoding's order (MSB first), -> the 16-bit word. (sh-emit16 code pos
;;;; word big) stores a word in a model's byte order (BIG 1: big-endian, the
;;;; SH-1 to SH-3; 0: little-endian, the SH-4). A PC-relative literal
;;;; (MOV.L @(disp,PC)) and its pool are the caller's, as sh-assemble
;;;; (asm.lisp) places them. Static-subset functions (docs/isa.md,
;;;; "Emitter").

(in-package :isa.sh)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun sh-encoder-name (insn-name)
    "the encoder of instruction INSN-NAME"
    (intern (concatenate 'string "SH-ENC/" (symbol-name insn-name)) :isa.sh)))

(defmacro define-sh-encoders ()
  (let ((done nil) (out nil))
    (dolist (m (sh-models))
      (dolist (i (isa-insn-list (sh-model-isa m)))
        (unless (member (insn-name i) done)
          (push (insn-name i) done)
          (push `(defun ,(sh-encoder-name (insn-name i)) ,(mapcar #'first (insn-fields i))
                   (declare ,@(mapcar (lambda (f) `(type (unsigned-byte 32) ,(first f))) (insn-fields i)))
                   (logior ,(insn-match i)
                           ,@(mapcar (lambda (f) `(ash (ldb (byte ,(third f) 0) ,(first f)) ,(second f)))
                                     (insn-fields i))))
                out))))
    `(progn ,@(nreverse out))))

(define-sh-encoders)

(defun sh-emit16 (code pos word big)
  "write WORD at POS of CODE, big-endian when BIG is 1; -> POS + 2"
  (declare (type (simple-array (unsigned-byte 8) (16384)) code)
           (type (unsigned-byte 32) pos) (type (unsigned-byte 16) word) (type (unsigned-byte 8) big))
  (if (= big 1)
      (setf (aref code pos) (ldb (byte 8 8) word)
            (aref code (+ pos 1)) (ldb (byte 8 0) word))
      (setf (aref code pos) (ldb (byte 8 0) word)
            (aref code (+ pos 1)) (ldb (byte 8 8) word)))
  (+ pos 2))
