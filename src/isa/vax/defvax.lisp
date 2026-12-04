;;;; defvax.lisp - VAX encodings (generated, gen/opcodes.lisp) and DEFVAX, an instruction's operands and semantics instantiated per model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings come from GNU binutils' opcode table (include/opcode/vax.h
;;;; [BINUTILS]) through tools/vaxgen, one line per opcode,
;;;;
;;;;   (defvaxenc addl2 "11000000 ........" :op #xC0 :args "rlml" :names ("addl2"))
;;;;
;;;; in definsn's notation over the first two bytes of the stream (the
;;;; decoder sees 16 bits, the first byte in bits 15-8), with the opcode,
;;;; the operand string and the mnemonics. DEFVAXENC only records it.
;;;;
;;;; The semantics name the instruction and its operands, one name per
;;;; pair of letters of the operand string:
;;;;
;;;;   (defvax addl2 (add sum) (:doc "ADDL2 add.rl, sum.ml") body)
;;;;
;;;; is (definsn vax780 addl2 "..." ...) and the same for every model. Its
;;;; operands are evaluated in order, as the processor evaluates the
;;;; specifiers [VAXARM], "Operand Specifiers" *(unverified)*, each by the
;;;; one decoder of spec.lisp, which its access and data type drive:
;;;;
;;;;   r  read      NAME is the value (a literal or immediate expanded to
;;;;                the data type: spec.lisp)
;;;;   m  modify    NAME is the value read; (put NAME v) writes it back at
;;;;                the same place
;;;;   w  write     (put NAME v) writes the operand (NAME is its LOC)
;;;;   a  address   NAME is the operand's address
;;;;   v  field     NAME is the field's base: a LOC, a register or an
;;;;                address (bits.lisp reads it)
;;;;   b  branch    NAME is the target: the displacement (a byte or a word
;;;;                of the stream, sign-extended) plus the address after it
;;;;
;;;; and NAME-LOC is the LOC of an m, w or v operand. Around the body DEFVAX
;;;; puts a block VAX-SEM (a raise leaves it), the read of the second
;;;; opcode byte of a two-byte opcode (FD xx, FF xx), and the subset: an
;;;; instruction of a group the model lacks (model.lisp) evaluates its
;;;; operands and raises the emulation exception (a group of :emulated) or
;;;; is a reserved instruction fault, and its body is not instantiated.
;;;;
;;;; Options besides :doc: (:only :vax780 ...) instantiates for these
;;;; models only (the others' encoding is refused, exec.lisp).

(in-package :isa.vax)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *vax-encodings* nil "((name encoding op args names) ...), the last defined first")

  (defun vax-encoding-entry (name)
    "the table entry of instruction NAME, or nil"
    (find name *vax-encodings* :key #'first))

  (defun vax-encoding (name)
    "the encoding string of NAME, or nil"
    (second (vax-encoding-entry name)))

  (defun vax-encodings ()
    "every encoding read: ((name encoding op args names) ...) in order"
    (reverse *vax-encodings*))

  (defun vax-type-bytes (c)
    "the size in bytes of the data type letter C"
    (ecase c (#\b 1) (#\w 2) ((#\l #\f) 4) ((#\q #\d #\g) 8) ((#\o #\h) 16)))

  (defun vax-float-kind (c)
    "the literal expansion of a read operand of type C: 0 an integer, 1 F, 2 D, 3 G, 4 H (spec.lisp)"
    (case c (#\f 1) (#\d 2) (#\g 3) (#\h 4) (t 0)))

  (defun vax-operands (args)
    "the operands of the operand string ARGS: ((access type bytes) ...)"
    (loop for i from 0 below (length args) by 2
          collect (list (char args i) (char args (1+ i)) (vax-type-bytes (char args (1+ i))))))

  ;; the groups of the subsets (model.lisp); the floating ones come from
  ;; the data types of the operands that are not addresses
  (defparameter *vax-named-groups*
    '((:octaword clrh movo movah pushah)
      (:movc movc3 movc5)
      (:string cmpc3 cmpc5 locc skpc scanc spanc matchc movtc movtuc)
      (:crc crc)
      (:decimal addp4 addp6 subp4 subp6 mulp divp cmpp3 cmpp4 movp ashp cvtlp cvtpl
                cvtps cvtsp cvtpt cvttp editpc))
    "the groups of instructions a subset may leave out, by name")

  (defun vax-groups (name args)
    "the groups instruction NAME (operand string ARGS) belongs to"
    (let ((g (loop for e in *vax-named-groups* when (member name (cdr e)) collect (car e))))
      (or g
          (remove-duplicates
           (loop for (acc ty) in (vax-operands args)
                 unless (char= acc #\a)
                   append (case ty (#\f '(:f-float)) (#\d '(:d-float)) (#\g '(:g-float)) (#\h '(:h-float))))))))

  (defun vax-group-action (m groups)
    "what model M (a keyword) does with an instruction of GROUPS: :run, :emulate or :reserved"
    (let* ((model (vax-model-isa m))
           (missing (remove-if (lambda (g) (model-has-all model (list g))) groups)))
      (cond ((null missing) :run)
            ((every (lambda (g) (member g (model-prop model :emulated))) missing) :emulate)
            (t :reserved)))))

(defmacro defvaxenc (name encoding &key op args names)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *vax-encodings*
           (cons (list ',name ,encoding ,op ,args ',names)
                 (remove ',name *vax-encodings* :key #'first)))
     ',name))

;; the evaluation of operand number I, (access type bytes), named NAME
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vax-loc-name (name) (intern (concatenate 'string (symbol-name name) "-LOC") :isa.vax))

  (defun vax-operand-bindings (names operands)
    "the LET* bindings that evaluate the operands in order"
    (loop for name in names
          for (acc ty bytes) in operands
          append (ecase acc
                   (#\r (if (= bytes 16)
                            `((,name (mcall opnd-read128 ,(vax-float-kind ty))) (,(gensym) (progn (exit-if-raised) 0)))
                            `((,name (wrap ,(* 8 bytes) (mcall opnd-read ,bytes ,(vax-float-kind ty))))
                              (,(gensym) (progn (exit-if-raised) 0)))))
                   (#\m `((,(vax-loc-name name) (mcall opnd-loc ,bytes 0)) (,(gensym) (progn (exit-if-raised) 0))
                          (,name (loc-read ,bytes ,(vax-loc-name name)))))
                   (#\w `((,(vax-loc-name name) (mcall opnd-loc ,bytes 0)) (,(gensym) (progn (exit-if-raised) 0))
                          (,name ,(vax-loc-name name))))
                   (#\a `((,name (mcall opnd-addr ,bytes)) (,(gensym) (progn (exit-if-raised) 0))))
                   (#\v `((,(vax-loc-name name) (mcall opnd-loc 1 1)) (,(gensym) (progn (exit-if-raised) 0))
                          (,name ,(vax-loc-name name))))
                   (#\b `((,name ,(if (= bytes 1)
                                      `(let ((d (sext 8 (next-byte)))) (wrap 32 (+ (vax-npc cpu) d)))
                                      `(let ((d (sext 16 (next-word)))) (wrap 32 (+ (vax-npc cpu) d)))))))))))

(defmacro defvax (name operand-names &rest options-and-body)
  (let ((opts nil) (only nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (let ((o (pop body)))
               (if (eq (car o) :only) (setq only (cdr o)) (push o opts))))
    (setq opts (nreverse opts))
    (let ((e (vax-encoding-entry name)))
      (unless e (error "DEFVAX ~S: no such encoding in gen/opcodes.lisp" name))
      (destructuring-bind (ename encoding op args names) e
        (declare (ignore ename names))
        (let* ((operands (vax-operands args))
               (groups (vax-groups name args))
               (puts (loop for n in operand-names for (acc nil bytes) in operands
                           when (member acc '(#\m #\w)) collect (list n bytes (vax-loc-name n)))))
          (unless (= (length operand-names) (length operands))
            (error "DEFVAX ~S: ~D operand names for ~S" name (length operand-names) args))
          `(progn
             ,@(loop for m in (vax-models)
                     for action = (vax-group-action m groups)
                     when (or (null only) (member m only))
                       collect
                       `(definsn ,(vax-model-isa m) ,name ,encoding ,@opts
                          (block vax-sem
                            (setf (vax-opcode cpu) ,op)
                            ,@(when (> op #xFF) '((next-byte) (exit-if-raised)))
                            ,(ecase action
                               (:reserved '(raise :illegal))
                               (:emulate
                                `(if (= (reg-field psl fpd) 1)
                                     (raise :emulate-fpd)
                                     (let* ,(vax-operand-bindings operand-names operands)
                                       (declare (ignorable ,@operand-names))
                                       ,@(loop for n in operand-names for (acc nil bytes) in operands
                                               for i from 0
                                               collect `(setf (aref (vax-emu cpu) ,i)
                                                              ,(case acc
                                                                 ((#\r) (if (> bytes 4) `(wrap 32 ,n) n))
                                                                 ((#\m #\w #\v) `(loc-val ,(vax-loc-name n)))
                                                                 (t n))))
                                       (setf (vax-nemu cpu) ,(length operands))
                                       (raise :emulate))))
                               (:run
                                `(let* ,(vax-operand-bindings operand-names operands)
                                   (declare (ignorable ,@operand-names))
                                   (macrolet ((put (op v)
                                                (let ((p (assoc op ',puts)))
                                                  (unless p (error "PUT of ~S: not a modify or write operand" op))
                                                  (list 'loc-write (second p) (third p) v))))
                                     ,@body))))
                            0)))
             ',name))))))
