;;;; defpdp11.lisp - PDP-11 encodings (generated, gen/opcodes.lisp) and DEFPDP11, an instruction's semantics instantiated per model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings come from GNU binutils' opcode table
;;;; (opcodes/pdp11-opc.c [BINUTILS]) through tools/pdp11gen, one line per
;;;; instruction,
;;;;
;;;;   (defpdp11enc mov "0001 ss:6 dd:6" :in (:lsi11 :pdp1134 ...) :ext :basic
;;;;     :syntax "mov src,dst")
;;;;
;;;; in definsn's notation over the 16-bit word, with the models that have
;;;; it (by binutils' extension sets, tools/pdp11gen/CMakeLists.txt),
;;;; binutils' extension and syntax, and (:also) its aliases. DEFPDP11ENC
;;;; only records it. The semantics name the instruction:
;;;;
;;;;   (defpdp11 mov (:doc "MOV src,dst") body)
;;;;
;;;; is (definsn lsi11 mov "..." ...) and the same for every model whose
;;;; table has it, each body resolved for its model, inside a block
;;;; PDP11-SEM that a raise leaves (state.lisp). A family that shares a
;;;; body is one form,
;;;;
;;;;   (defpdp11* (mov movb) (:doc ...) body)
;;;;
;;;; in which the symbol SZ is the operand size in bits: 8 when the
;;;; mnemonic ends in b (movb, clrb), else 16. Options besides :doc:
;;;; (:only :j11 ...) instantiates for these models only.

(in-package :isa.pdp11)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *pdp11-encodings* nil "((name encoding models ext syntax also) ...), the last defined first")

  (defun pdp11-encoding-entry (name m)
    "the table entry of instruction NAME in model M (a keyword), or nil"
    (find-if (lambda (e) (and (eq (first e) name) (member m (third e)))) *pdp11-encodings*))

  (defun pdp11-encoding (name m)
    "the encoding string of NAME in model M, or nil"
    (second (pdp11-encoding-entry name m)))

  (defun pdp11-encodings (&optional m)
    "every encoding read (of model M): ((name encoding models ext syntax also) ...) in order"
    (remove-if-not (lambda (e) (or (null m) (member m (third e)))) (reverse *pdp11-encodings*)))

  (defun pdp11-size-of (name)
    "the operand size in bits of instruction NAME: 8 for the byte form of a
     word instruction (movb of mov: the name with a b at its end, the word
     form also in the table), else 16"
    (let* ((s (symbol-name name)) (n (length s)))
      (if (and (> n 1) (char-equal (char s (1- n)) #\b)
               (find (subseq s 0 (1- n)) *pdp11-encodings* :key (lambda (e) (symbol-name (first e)))
                     :test #'string=))
          8 16))))

(defmacro defpdp11enc (name encoding &key in ext syntax also)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *pdp11-encodings*
           (cons (list ',name ,encoding ',in ,ext ,syntax ',also)
                 (remove-if (lambda (e) (eq (first e) ',name)) *pdp11-encodings*)))
     ',name))

(defmacro defpdp11 (name &rest options-and-body)
  (let ((opts nil) (only nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (let ((o (pop body)))
               (if (eq (car o) :only) (setq only (cdr o)) (push o opts))))
    (setq opts (nreverse opts))
    (unless (find name *pdp11-encodings* :key #'first)
      (error "DEFPDP11 ~S: no such encoding in gen/opcodes.lisp" name))
    `(progn
       ,@(loop for m in (pdp11-models)
               for e = (pdp11-encoding-entry name m)
               when (and e (or (null only) (member m only)))
                 collect `(definsn ,(pdp11-model-isa m) ,name ,(second e) ,@opts
                            (block pdp11-sem ,@body 0)))
       ',name)))

(defmacro defpdp11* (names &rest options-and-body)
  "DEFPDP11 of each of NAMES, the symbol SZ in the body its size (header)"
  `(progn ,@(mapcar (lambda (n) `(defpdp11 ,n ,@(subst (pdp11-size-of n) 'sz options-and-body))) names)))
