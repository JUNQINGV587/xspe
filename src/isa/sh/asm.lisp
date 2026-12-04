;;;; asm.lisp - a SuperH assembler at compile time, for tests and programs, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (sh-assemble model forms org) -> the 16-bit words of FORMS placed at
;;;; ORG, for MODEL (a keyword: its table and its byte order). A form is
;;;;
;;;;   label                     a symbol: the address of the next word
;;;;   (name v ...)              the instruction NAME (gen/opcodes.lisp) with
;;;;                             its fields' values in the encoding's order
;;;;                             (MSB first): (add.i.n 3 -1) is ADD #-1,R3
;;;;   (.word v) (.long v)       data; .long is aligned to 4 by a NOP before
;;;;                             it when needed, its halves in the model's
;;;;                             byte order
;;;;   (.align4)                 a NOP when the next word is not at a
;;;;                             multiple of 4
;;;;
;;;; A field's value may be negative (it is cut to the field's width) or,
;;;; for the d field of a branch or a PC-relative load, a label: the
;;;; displacement from the operand PC (the instruction + 4; rounded down
;;;; to 4 for a longword load and MOVA), scaled by 2 or 4.

(in-package :isa.sh)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun sh-asm-scale (name)
    "the scale of a label displacement of instruction NAME: 2 or 4, and whether the base is rounded to 4"
    (let ((s (symbol-name name)))
      (cond ((or (search "MOV.L.DISPPC" s) (search "MOVA" s)) (values 4 t))
            (t (values 2 nil)))))

  (defun sh-asm-size (form addr)
    "the bytes FORM takes at ADDR"
    (cond ((symbolp form) 0)
          ((eq (first form) '.long) (if (= (mod addr 4) 0) 4 6))
          ((eq (first form) '.align4) (if (= (mod addr 4) 0) 0 2))
          (t 2)))

  (defun sh-assemble (model forms org)
    "FORMS (header) as a list of 16-bit words from ORG"
    (let ((labels nil) (addr org) (out nil)
          (big (eq (model-prop (sh-model-isa model) :endian) :big))
          (isa (sh-model-isa model)))
      (dolist (f forms)
        (when (symbolp f) (push (cons f addr) labels))
        (incf addr (sh-asm-size f addr)))
      (setq addr org)
      (dolist (f forms)
        (cond
          ((symbolp f) nil)
          ((eq (first f) '.word) (push (ldb (byte 16 0) (second f)) out) (incf addr 2))
          ((eq (first f) '.align4)
           (unless (= (mod addr 4) 0) (push #x0009 out) (incf addr 2)))
          ((eq (first f) '.long)
           (unless (= (mod addr 4) 0) (push #x0009 out) (incf addr 2))
           (let ((v (ldb (byte 32 0) (second f))))
             (if big
                 (progn (push (ldb (byte 16 16) v) out) (push (ldb (byte 16 0) v) out))
                 (progn (push (ldb (byte 16 0) v) out) (push (ldb (byte 16 16) v) out))))
           (incf addr 4))
          (t
           (let* ((name (first f)) (i (find-insn isa name)) (vals (rest f)) (word (insn-match i)))
             (unless (= (length vals) (length (insn-fields i)))
               (error "sh-assemble: ~S takes ~D fields ~S" name (length (insn-fields i))
                      (mapcar #'first (insn-fields i))))
             (loop for (fname pos width) in (insn-fields i)
                   for v in vals
                   do (let ((x (if (symbolp v)
                                   (let ((to (cdr (assoc v labels))))
                                     (unless to (error "sh-assemble: no label ~S" v))
                                     (multiple-value-bind (scale round) (sh-asm-scale name)
                                       (let* ((base (if round (logandc2 (+ addr 4) 3) (+ addr 4)))
                                              (dd (- to base)))
                                         (unless (= (mod dd scale) 0)
                                           (error "sh-assemble: ~S to ~S is not a multiple of ~D" name v scale))
                                         (/ dd scale))))
                                   v)))
                        (declare (ignorable fname))
                        (setq word (dpb x (byte width pos) word))))
             (push word out)
             (incf addr 2)))))
      (nreverse out))))
