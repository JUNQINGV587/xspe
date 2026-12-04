;;;; asm.lisp - an Alpha assembler at compile time, for tests and programs, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (alpha-assemble model forms org) -> the 32-bit words of FORMS placed
;;;; at ORG, for MODEL (a keyword: its table). A form is
;;;;
;;;;   label                     a symbol: the address of the next word
;;;;   (name v ...)              the instruction NAME (gen/opcodes.lisp) with
;;;;                             its fields' values in the encoding's order
;;;;                             (MSB first): (addq.i 1 5 2) is
;;;;                             ADDQ R1,#5,R2, (ldq 1 30 -8) LDQ R1,-8(R30)
;;;;   (.long v)                 a 32-bit datum
;;;;   (.quad v)                 a 64-bit datum, low longword first
;;;;                             (little-endian), aligned to 8 by a zero
;;;;                             longword when needed
;;;;
;;;; A field's value may be negative (it is cut to the field's width) or,
;;;; for the disp field of a branch format instruction, a label: the
;;;; displacement in longwords from the updated PC (the instruction + 4).

(in-package :isa.alpha)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun alpha-asm-size (form addr)
    "the bytes FORM takes at ADDR"
    (cond ((symbolp form) 0)
          ((eq (first form) '.quad) (if (= (mod addr 8) 0) 8 12))
          (t 4)))

  (defun alpha-assemble (model forms org)
    "FORMS (header) as a list of 32-bit words from ORG"
    (let ((labels nil) (addr org) (out nil) (isa (alpha-model-isa model)))
      (dolist (f forms)
        (when (symbolp f) (push (cons f addr) labels))
        (incf addr (alpha-asm-size f addr)))
      (setq addr org)
      (dolist (f forms)
        (cond
          ((symbolp f) nil)
          ((eq (first f) '.long) (push (ldb (byte 32 0) (second f)) out) (incf addr 4))
          ((eq (first f) '.quad)
           (unless (= (mod addr 8) 0) (push 0 out) (incf addr 4))
           (push (ldb (byte 32 0) (second f)) out)
           (push (ldb (byte 32 32) (second f)) out)
           (incf addr 8))
          (t
           (let* ((name (first f)) (i (find-insn isa name)) (vals (rest f)))
             (unless i (error "alpha-assemble: ~S is not an instruction of ~S" name model))
             (let ((word (insn-match i)))
               (unless (= (length vals) (length (insn-fields i)))
                 (error "alpha-assemble: ~S takes ~D fields ~S" name (length (insn-fields i))
                        (mapcar #'first (insn-fields i))))
               (loop for (fname pos width) in (insn-fields i)
                     for v in vals
                     do (let ((x (if (symbolp v)
                                     (let ((to (cdr (assoc v labels))))
                                       (unless to (error "alpha-assemble: no label ~S" v))
                                       (let ((dd (- to (+ addr 4))))
                                         (unless (= (mod dd 4) 0)
                                           (error "alpha-assemble: ~S to ~S is not a multiple of 4" name v))
                                         (/ dd 4)))
                                     v)))
                          (declare (ignorable fname))
                          (setq word (dpb x (byte width pos) word))))
               (push word out)
               (incf addr 4))))))
      (nreverse out))))
