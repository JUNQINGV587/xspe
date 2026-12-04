;;;; asm.lisp - a compile-time JVM assembler, Jasmin-like Lisp forms, made from the opcode table and the encodings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A method's code is a list: a symbol is a label, and a list
;;;; (mnemonic operand...) an instruction, its operands those of its row
;;;; (optab.lisp) in order, the zero bytes left out, for example
;;;;
;;;;   ((iconst_0) (istore_1)
;;;;    top (iload_1) (bipush 10) (if_icmpge done) (iinc 1 1) (goto top)
;;;;    done (iload_1) (ireturn))
;;;;
;;;; A branch operand is a label or a signed offset; a constant pool
;;;; operand is the index. The wide forms are (wide iload 300), (wide iinc
;;;; 300 -1000). (org n) fills with nop (0) up to the code offset N.
;;;; The switches take their tables ([JVMS21] 6.5.tableswitch,
;;;; 6.5.lookupswitch):
;;;;
;;;;   (tableswitch default low (label ...))      the labels of low, low + 1, ...
;;;;   (lookupswitch default ((key label) ...))   sorted by key here
;;;;
;;;; and the assembler puts their padding, relative to the code's first
;;;; byte (the code starts at offset 0). Each value must fit its field (a
;;;; signed field its signed range): the assembler refuses what the
;;;; encoding cannot hold, and an instruction the model lacks
;;;; (invokedynamic in jdk102). The bytes of a plain instruction are
;;;; ISA-ENCODE's over the model's DEFINSN encoding, the one the decoder
;;;; reads. Compile-time code (full CL).

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun jvm-asm-row (x)
    "the row of the instruction form X"
    (if (string-equal (symbol-name (first x)) "WIDE")
        (jvm-op (second x) t)
        (jvm-op (first x))))

  (defun jvm-asm-operands (x)
    (if (string-equal (symbol-name (first x)) "WIDE") (cddr x) (cdr x)))

  (defun jvm-switch-pad (at) (mod (- 3 at) 4))

  (defun jvm-asm-length (x at)
    "the bytes of the instruction form X at code offset AT"
    (when (string-equal (symbol-name (first x)) "ORG")
      (when (< (second x) at) (error "jvm-assemble: (org ~D) at ~D" (second x) at))
      (return-from jvm-asm-length (- (second x) at)))
    (let ((o (jvm-asm-row x)))
      (case (jvm-op-mnemonic o)
        (tableswitch (+ 1 (jvm-switch-pad at) 12 (* 4 (length (fourth x)))))
        (lookupswitch (+ 1 (jvm-switch-pad at) 8 (* 8 (length (third x)))))
        (t (jvm-op-length o)))))

  (defun jvm-asm-label (v labels)
    (if (symbolp v)
        (or (cdr (assoc v labels)) (error "jvm-assemble: no label ~S" v))
        v))

  (defun jvm-asm-fit (name v w signed)
    (unless (and (integerp v) (if signed (<= (- (ash 1 (1- w))) v (1- (ash 1 (1- w)))) (<= 0 v (1- (ash 1 w)))))
      (error "jvm-assemble: ~A ~S does not fit ~:[~;signed ~]~D bits" name v signed w))
    (ldb (byte w 0) v))

  (defun jvm-u32-bytes (v) (loop for s from 24 downto 0 by 8 collect (ldb (byte 8 s) v)))

  (defun jvm-asm-insn (model x at labels)
    "the bytes of the instruction form X at code offset AT"
    (when (string-equal (symbol-name (first x)) "ORG")
      (return-from jvm-asm-insn (make-list (- (second x) at) :initial-element 0)))
    (let* ((o (jvm-asm-row x)) (ops (jvm-asm-operands x)) (m (jvm-op-mnemonic o)))
      (case m
        ((tableswitch lookupswitch)
         (append (list (jvm-op-opcode o))
                 (make-list (jvm-switch-pad at) :initial-element 0)
                 (flet ((off (l) (ldb (byte 32 0) (- (jvm-asm-label l labels) at))))
                   (if (eq m 'tableswitch)
                       (destructuring-bind (default low targets) ops
                         (append (jvm-u32-bytes (off default)) (jvm-u32-bytes (ldb (byte 32 0) low))
                                 (jvm-u32-bytes (ldb (byte 32 0) (+ low (length targets) -1)))
                                 (loop for l in targets append (jvm-u32-bytes (off l)))))
                       (destructuring-bind (default pairs) ops
                         (append (jvm-u32-bytes (off default)) (jvm-u32-bytes (length pairs))
                                 (loop for (k l) in (sort (copy-list pairs) #'< :key #'first)
                                       append (append (jvm-u32-bytes (ldb (byte 32 0) k)) (jvm-u32-bytes (off l))))))))))
        (t
         (let ((fields (remove :zero (jvm-op-operands o) :key #'third)) (plist nil))
           (unless (= (length fields) (length ops))
             (error "jvm-assemble: ~(~A~) takes ~D operands" (jvm-op-name o) (length fields)))
           (unless (member model (jvm-entry-models (and (eq m 'invokedynamic) '(:indy))))
             (error "jvm-assemble: the model ~(~A~) has no ~(~A~)" model m))
           (loop for (name w kind) in fields for v in ops
                 do (setq plist (list* (intern (symbol-name name) :keyword)
                                       (if (eq kind :branch)
                                           (jvm-asm-fit name (- (jvm-asm-label v labels) at) w t)
                                           (jvm-asm-fit name v w (eq kind :imm)))
                                       plist)))
           (let ((word (apply #'isa-encode (jvm-model-isa model) (jvm-op-name o) plist)))
             (loop for i below (jvm-op-length o) collect (ldb (byte 8 (- 40 (* 8 i))) word))))))))

  (defun jvm-assemble (model code)
    "the bytes of CODE (a list of labels and instruction forms) for MODEL (a keyword)"
    (let ((labels nil) (at 0) (bytes nil))
      (dolist (x code)
        (if (symbolp x) (push (cons x at) labels) (incf at (jvm-asm-length x at))))
      (setq at 0)
      (dolist (x code (nreverse bytes))
        (unless (symbolp x)
          (let ((b (jvm-asm-insn model x at labels)))
            (unless (= (length b) (jvm-asm-length x at)) (error "jvm-assemble: the length of ~S" x))
            (dolist (y b) (push y bytes))
            (incf at (length b))))))))
