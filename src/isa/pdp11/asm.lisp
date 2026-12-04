;;;; asm.lisp - a PDP-11 assembler at compile time, for tests and programs, from the same encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (pdp11-assemble model forms org) -> the 16-bit words of FORMS placed at
;;;; ORG, for MODEL (a keyword: its table). A form is
;;;;
;;;;   label                 a symbol: the address of the next word
;;;;   (name x ...)          the instruction NAME (gen/opcodes.lisp) with its
;;;;                         fields' values in the encoding's order (MSB
;;;;                         first): (mov (imm 5) r0) is MOV #5,R0, (mul r2 r3)
;;;;                         is MUL R3,R2 (the register field comes first)
;;;;   (.word v ...)         data words
;;;;
;;;; A field's value, by the field's name (tools/pdp11gen/pdp11gen.c):
;;;;
;;;;   ss dd fss fdd   an operand: r0-r7 (sp is r6, pc r7) mode 0, or
;;;;                   (@ r) 1, (+ r) 2, (@+ r) 3, (- r) 4, (@- r) 5,
;;;;                   (x r) 6 and (@ x r) 7 with an index x (a number or
;;;;                   a label), and the PC's modes (imm n) 27, (abs a) 37,
;;;;                   (rel label) 67, (@rel label) 77. An index, an
;;;;                   immediate or an address is a word after the
;;;;                   instruction, the source's before the destination's.
;;;;   r               a register: r0-r7, sp, pc, or a number
;;;;   off             a label: a branch's signed word offset from the next
;;;;                   word, or SOB's backward one; or a number
;;;;   ac n            a number
;;;;
;;;; A number may be negative (cut to the field's width).

(in-package :isa.pdp11)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun pdp11-asm-reg (x)
    "the number of register X (r0-r7, sp, pc, or a number)"
    (if (integerp x)
        x
        (let ((s (string-downcase (symbol-name x))))
          (cond ((string= s "sp") 6) ((string= s "pc") 7)
                ((and (= (length s) 2) (char= (char s 0) #\r) (digit-char-p (char s 1)))
                 (digit-char-p (char s 1)))
                (t (error "pdp11-assemble: ~S is not a register" x))))))

  (defun pdp11-asm-mode (op)
    "an operand form OP -> (spec extra) with EXTRA nil, or (:word v) / (:rel label) / (:abs v)"
    (if (atom op)
        (list (pdp11-asm-reg op) nil)
        (let ((k (if (symbolp (first op)) (string-downcase (symbol-name (first op))) "")))
          (cond
            ((string= k "@") (if (= (length op) 2)
                                 (list (+ #o10 (pdp11-asm-reg (second op))) nil)
                                 (list (+ #o70 (pdp11-asm-reg (third op))) (list :word (second op)))))
            ((string= k "+") (list (+ #o20 (pdp11-asm-reg (second op))) nil))
            ((string= k "@+") (list (+ #o30 (pdp11-asm-reg (second op))) nil))
            ((string= k "-") (list (+ #o40 (pdp11-asm-reg (second op))) nil))
            ((string= k "@-") (list (+ #o50 (pdp11-asm-reg (second op))) nil))
            ((string= k "imm") (list #o27 (list :word (second op))))
            ((string= k "abs") (list #o37 (list :word (second op))))
            ((string= k "rel") (list #o67 (list :rel (second op))))
            ((string= k "@rel") (list #o77 (list :rel (second op))))
            (t (list (+ #o60 (pdp11-asm-reg (second op))) (list :word (first op))))))))

  (defun pdp11-asm-operand-field-p (fname)
    (member (symbol-name fname) '("SS" "DD" "FSS" "FDD") :test #'string=))

  (defun pdp11-asm-size (isa form)
    "the bytes FORM takes"
    (cond ((symbolp form) 0)
          ((eq (first form) '.word) (* 2 (length (rest form))))
          (t (let ((i (find-insn isa (first form))) (n 2))
               (loop for (fname) in (insn-fields i) for v in (rest form)
                     when (and (pdp11-asm-operand-field-p fname) (second (pdp11-asm-mode v)))
                       do (incf n 2))
               n))))

  (defun pdp11-assemble (model forms org)
    "FORMS (header) as a list of 16-bit words from ORG"
    (let ((labs nil) (addr org) (out nil) (isa (pdp11-model-isa model)))
      (dolist (f forms)
        (when (symbolp f) (push (cons f addr) labs))
        (incf addr (pdp11-asm-size isa f)))
      (labels ((value (v)
                 (if (symbolp v)
                     (or (cdr (assoc v labs)) (error "pdp11-assemble: no label ~S" v))
                     v)))
        (setq addr org)
        (dolist (f forms)
          (cond
            ((symbolp f) nil)
            ((eq (first f) '.word)
             (dolist (v (rest f)) (push (ldb (byte 16 0) (value v)) out) (incf addr 2)))
            (t
             (let* ((i (find-insn isa (first f))) (vals (rest f)) (word (insn-match i)) (extra nil))
               (unless (= (length vals) (length (insn-fields i)))
                 (error "pdp11-assemble: ~S takes ~D fields ~S" (first f) (length (insn-fields i))
                        (mapcar #'first (insn-fields i))))
               (loop for (fname pos width) in (insn-fields i)
                     for v in vals
                     do (let* ((fn (symbol-name fname))
                               (x (cond
                                    ((pdp11-asm-operand-field-p fname)
                                     (let ((m (pdp11-asm-mode v)))
                                       (when (second m) (push (second m) extra))
                                       (first m)))
                                    ((string= fn "R") (pdp11-asm-reg v))
                                    ((and (string= fn "OFF") (symbolp v))
                                     (let ((dd (- (value v) (+ addr 2))))
                                       (unless (evenp dd) (error "pdp11-assemble: odd branch to ~S" v))
                                       (if (= width 6) (- (/ dd 2)) (/ dd 2))))
                                    (t (value v)))))
                          (setq word (dpb x (byte width pos) word))))
               (push word out)
               (incf addr 2)
               (dolist (e (reverse extra))
                 (push (ldb (byte 16 0)
                            (if (eq (first e) :rel)
                                (- (value (second e)) (+ addr 2))
                                (value (second e))))
                       out)
                 (incf addr 2)))))))
      (nreverse out))))
