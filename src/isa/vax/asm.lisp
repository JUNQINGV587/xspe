;;;; asm.lisp - a VAX assembler at compile time, from the opcode table and its operand strings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (vax-assemble forms org) -> the program's bytes. FORMS are labels
;;;; (symbols) and instructions (mnemonic operand ...), the mnemonic any of
;;;; binutils' names of an opcode (addl2, bneq, clrq, movaf ...: :names in
;;;; gen/opcodes.lisp). Each operand is encoded for its access and data type
;;;; (the opcode's :args, spec.lisp gives the modes):
;;;;
;;;;   an integer            a read operand: a short literal when it is 0-63
;;;;                         (an integer type), else immediate
;;;;   (lit n)               the short literal n (0-63; for a floating type,
;;;;                         its exponent and fraction bits)
;;;;   (imm v)               immediate #v: the operand's bytes
;;;;   (r n)                 register Rn
;;;;   (def n)               register deferred (Rn)
;;;;   (inc n) (dec n)       (Rn)+, -(Rn)
;;;;   (incdef n)            @(Rn)+
;;;;   (disp d n) (dispdef d n)   d(Rn), @d(Rn): the shortest displacement
;;;;   (abs a)               absolute @#a
;;;;   (pcrel target)        a PC-relative longword displacement to a label
;;;;                         or an address
;;;;   (idx spec n)          SPEC indexed by Rn: SPEC[Rn]
;;;;   label or integer      a branch target (b operands)
;;;;
;;;; and the pseudo-instructions (byte v...), (word v...), (long v...) of
;;;; data, (align n), NOPs to the next multiple of n, and (casetab label...), CASE's table of word displacements from
;;;; the table's own address. Sizes do not depend on labels, so the
;;;; assembler is two passes over the same lengths. Anything else is an
;;;; error naming it.

(in-package :isa.vax)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vax-find-mnemonic (mn)
    "the table entry (name encoding op args names) with the mnemonic MN, or an error"
    (let ((s (string-downcase (symbol-name mn))))
      (or (find-if (lambda (e) (member s (fifth e) :test #'string=)) *vax-encodings*)
          (error "vax-assemble: no mnemonic ~A" s))))

  (defun vax-le-bytes (v n)
    "the N bytes of V, little-endian"
    (loop for i from 0 below n collect (ldb (byte 8 (* 8 i)) v)))

  (defun vax-value (x labels)
    "an integer, or the address of label X (0 in the first pass)"
    (cond ((integerp x) x)
          ((symbolp x) (if labels (or (cdr (assoc x labels)) (error "vax-assemble: no label ~S" x)) 0))
          (t (error "vax-assemble: not a value ~S" x))))

  (defun vax-disp-mode (d)
    "the displacement mode (A byte, C word, E long) and size of D"
    (cond ((<= -128 d 127) (values #xA 1)) ((<= -32768 d 32767) (values #xC 2)) (t (values #xE 4))))

  (defun vax-spec-bytes (op acc ty pc labels)
    "the bytes of operand OP of access ACC and type TY, its specifier at PC"
    (let ((size (vax-type-bytes ty)))
      (cond
        ((integerp op)
         (if (and (char= acc #\r) (<= 0 op 63) (zerop (vax-float-kind ty)))
             (list op)
             (cons #x8F (vax-le-bytes op size))))
        ((symbolp op) (error "vax-assemble: a label ~S as an operand (use (pcrel ~S))" op op))
        (t
         (destructuring-bind (k &rest a) op
           (ecase k
             (lit (list (logand (first a) 63)))
             (imm (cons #x8F (vax-le-bytes (vax-value (first a) labels) size)))
             (r (list (logior #x50 (first a))))
             (def (list (logior #x60 (first a))))
             (dec (list (logior #x70 (first a))))
             (inc (list (logior #x80 (first a))))
             (incdef (list (logior #x90 (first a))))
             ((disp dispdef)
              (multiple-value-bind (m n) (vax-disp-mode (first a))
                (cons (logior (ash (+ m (if (eq k 'dispdef) 1 0)) 4) (second a))
                      (vax-le-bytes (first a) n))))
             (abs (cons #x9F (vax-le-bytes (vax-value (first a) labels) 4)))
             (pcrel (let ((target (vax-value (first a) labels)))
                      (cons #xEF (vax-le-bytes (- target (+ pc 5)) 4))))
             (idx (cons (logior #x40 (second a))
                        (vax-spec-bytes (first a) acc ty (+ pc 1) labels)))))))))

  (defun vax-insn-bytes (form pc labels)
    "the bytes of FORM at PC"
    (destructuring-bind (mn &rest ops) form
      (case mn
        (byte (loop for v in ops collect (logand (vax-value v labels) #xFF)))
        (word (loop for v in ops append (vax-le-bytes (vax-value v labels) 2)))
        (long (loop for v in ops append (vax-le-bytes (vax-value v labels) 4)))
        (align (make-list (mod (- pc) (first ops)) :initial-element 1))   ; NOPs
        (casetab (loop for l in ops append (vax-le-bytes (if labels (- (vax-value l labels) pc) 0) 2)))
        (t
         (let* ((e (vax-find-mnemonic mn)) (code (third e))
                (operands (vax-operands (fourth e)))
                (out (if (> code #xFF) (list (logand code #xFF) (ash code -8)) (list code))))
           (unless (= (length ops) (length operands))
             (error "vax-assemble: ~A takes ~D operands" mn (length operands)))
           (loop for op in ops for (acc ty size) in operands
                 do (setq out
                          (append out
                                  (if (char= acc #\b)
                                      (let* ((after (+ pc (length out) size))
                                             (d (if labels (- (vax-value op labels) after) 0)))
                                        (when (and labels (not (if (= size 1) (<= -128 d 127) (<= -32768 d 32767))))
                                          (error "vax-assemble: branch ~A to ~S out of range" mn op))
                                        (vax-le-bytes d size))
                                      (vax-spec-bytes op acc ty (+ pc (length out)) labels)))))
           out)))))

  (defun vax-assemble (forms org)
    "the bytes of FORMS at ORG (header)"
    (let ((labels nil) (pc org))
      (dolist (f forms)
        (if (symbolp f)
            (push (cons f pc) labels)
            (incf pc (length (vax-insn-bytes f pc nil)))))
      (push (cons :pass-2 0) labels)        ; non-nil: the second pass
      (let ((out nil) (pc org))
        (dolist (f forms)
          (unless (symbolp f)
            (let ((b (vax-insn-bytes f pc labels)))
              (setq out (append out b))
              (incf pc (length b)))))
        out))))
