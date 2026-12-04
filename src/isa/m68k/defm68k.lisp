;;;; defm68k.lisp - 680x0 encodings (generated, gen/opcodes.lisp) and DEFM68K, an instruction's semantics instantiated per model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings come from GNU binutils' opcode table (opcodes/m68k-opc.c
;;;; [BINUTILS]) through tools/m68kgen, one line per encoding and set of
;;;; models,
;;;;
;;;;   (defm68kenc addb.ea.d "1101 dx:3 000 ea:6 | ................" :in (:m68000 ...)
;;;;     :args ";bDd" :words 1)
;;;;
;;;; in definsn's notation over the first two opcode words (the decoder sees
;;;; 32 bits: a one-word instruction's second word is not decoded), with
;;;; the models that have it, binutils' operand string and the number of
;;;; opcode words. DEFM68KENC only records it.
;;;;
;;;; The semantics name the instruction:
;;;;
;;;;   (defm68k addb.ea.d (:doc "ADD <ea>,Dn") body)
;;;;
;;;; is (definsn m68000 addb.ea.d "..." ...) and the same for every model
;;;; whose table has it, each body resolved for its model. A family of
;;;; sizes is one form,
;;;;
;;;;   (defm68k* (addb.ea.d addw.ea.d addl.ea.d) (:doc ...) body)
;;;;
;;;; in which the symbol SZ is the size in bits (8, 16, 32) that the
;;;; mnemonic's last letter (b w l) gives. Around the body DEFM68K puts:
;;;;
;;;;   - a block M68K-SEM, which a raise leaves (state.lisp);
;;;;   - for a two-word instruction, the second opcode word read (npc past
;;;;     it; the decoder's copy was read without a fault, exec.lisp);
;;;;   - for each general effective address operand, the check that its
;;;;     mode is one the operand string allows (binutils' categories, below):
;;;;     another mode is an illegal instruction [M68000PM] 2.2, as the
;;;;     encoding is not that instruction.
;;;;
;;;; Options besides :doc: (:only :m68020 ...) instantiates for these
;;;; models only. A model whose table has no such instruction gets none.

(in-package :isa.m68k)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *m68k-encodings* nil "((name encoding models args words) ...), the last defined first")

  (defun m68k-encoding-entry (name m)
    "the table entry of instruction NAME in model M (a keyword), or nil"
    (find-if (lambda (e) (and (eq (first e) name) (member m (third e)))) *m68k-encodings*))

  (defun m68k-encoding (name m)
    "the encoding string of NAME in model M, or nil"
    (second (m68k-encoding-entry name m)))

  (defun m68k-encodings (&optional m)
    "every encoding read (of model M): ((name encoding models args words) ...) in order"
    (remove-if-not (lambda (e) (or (null m) (member m (third e)))) (reverse *m68k-encodings*)))

  ;; binutils' effective address categories (include/opcode/m68k.h): the
  ;; modes each allows, as (mode reg) with reg nil for all eight; mode 7's
  ;; registers are 0 abs.W, 1 abs.L, 2 d16(PC), 3 d8(PC,Xn), 4 #imm
  (defparameter *ea-categories*
    '((#\* (0 1 2 3 4 5 6) (0 1 2 3 4))   ; all
      (#\~ (2 3 4 5 6) (0 1))             ; alterable memory
      (#\% (0 1 2 3 4 5 6) (0 1))         ; alterable
      (#\; (0 2 3 4 5 6) (0 1 2 3 4))     ; data
      (#\@ (0 2 3 4 5 6) (0 1 2 3))       ; data, not immediate
      (#\! (2 5 6) (0 1 2 3))             ; control
      (#\& (2 5 6) (0 1))                 ; alterable control
      (#\$ (0 2 3 4 5 6) (0 1))           ; alterable data
      (#\? (0 2 5 6) (0 1))               ; alterable control, or Dn
      (#\/ (0 2 5 6) (0 1 2 3))           ; control, or Dn
      (#\> (2 4 5 6) (0 1))               ; FSAVE's
      (#\< (2 3 5 6) (0 1 2 3))           ; FRESTORE's
      (#\| (2 3 4 5 6) (0 1 2 3 4)))      ; memory
    "(category modes mode-7-registers) for each general operand kind")

  (defun ea-category-mask (c)
    "the 64-bit set of the (mode * 8 + reg) values category C allows"
    (let ((e (assoc c *ea-categories*)) (m 0))
      (unless e (error "unknown effective address category ~S" c))
      (dolist (mode (second e)) (setq m (logior m (ash #xFF (* 8 mode)))))
      (dolist (r (third e)) (setq m (logior m (ash 1 (+ 56 r)))))
      m))

  (defun ea-category-p (c) (assoc c *ea-categories*))

  (defun m68k-ea-operands (args)
    "the general operands of the operand string ARGS: ((category place) ...)"
    (let ((s (if (and (> (length args) 0) (char= (char args 0) #\.)) (subseq args 1) args)) (out nil))
      (loop for i from 0 below (1- (length s)) by 2
            for k = (char s i) for p = (char s (1+ i))
            when (ea-category-p k) do (push (list k p) out))
      (nreverse out)))

  (defun m68k-ea-checks (args)
    "the test that every general operand of ARGS has a mode it allows"
    (let ((tests (mapcar (lambda (op)
                           (destructuring-bind (c p) op
                             (let ((idx (if (char= p #\d) '(logior (ash dm 3) dr) 'ea)))
                               `(logbitp ,idx ,(ea-category-mask c)))))
                         (m68k-ea-operands args))))
      (cond ((null tests) t) ((null (cdr tests)) (car tests)) (t `(and ,@tests)))))

  (defun m68k-size-of (name)
    "the size in bits the mnemonic of NAME gives by its last letter: b 8, w 16, l 32"
    (let* ((s (symbol-name name)) (mn (subseq s 0 (or (position #\. s) (length s)))))
      (ecase (char-downcase (char mn (1- (length mn))))
        (#\b 8) (#\w 16) (#\l 32)))))

(defmacro defm68kenc (name encoding &key in args words)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (setq *m68k-encodings*
           (cons (list ',name ,encoding ',in ,args ,words)
                 (remove-if (lambda (e) (and (eq (first e) ',name) (equal (third e) ',in)))
                            *m68k-encodings*)))
     ',name))

(defmacro defm68k (name &rest options-and-body)
  (let ((opts nil) (only nil) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (let ((o (pop body)))
               (if (eq (car o) :only) (setq only (cdr o)) (push o opts))))
    (setq opts (nreverse opts))
    (unless (find name *m68k-encodings* :key #'first)
      (error "DEFM68K ~S: no such encoding in gen/opcodes.lisp" name))
    `(progn
       ,@(loop for m in (m68k-models)
               for e = (m68k-encoding-entry name m)
               when (and e (or (null only) (member m only)))
                 collect (let ((check (m68k-ea-checks (fourth e))))
                           `(definsn ,(m68k-model-isa m) ,name ,(second e) ,@opts
                              (block m68k-sem
                                ,@(when (= (fifth e) 2)
                                    ;; the second opcode word, read again with its fault (exec.lisp)
                                    '((next-word) (exit-if-raised)))
                                ,(if (eq check t)
                                     `(progn ,@body)
                                     `(if ,check (progn ,@body) (raise :illegal)))
                                0))))
       ',name)))

(defmacro defm68k* (names &rest options-and-body)
  "DEFM68K of each of NAMES, the symbol SZ in the body its size (header)"
  `(progn ,@(mapcar (lambda (n) `(defm68k ,n ,@(subst (m68k-size-of n) 'sz options-and-body))) names)))
