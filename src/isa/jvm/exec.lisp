;;;; exec.lisp - the JVM as a guest: per model, the executor, decoder, lengths, step and run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after every DEFJVM. For each model M of the build DEFINE-JVM-CPUS
;;;; defines
;;;;
;;;;   (M-execute cpu insn)  run the instruction word INSN (the opcode and
;;;;                         the five bytes after it, big-endian)
;;;;   (M-decode insn)       its instruction's index in M, or -1
;;;;   (M-step cpu)          one instruction, then the delivery of the
;;;;                         exception it raised, if any (DELIVER below)
;;;;   (M-run cpu max)       steps until the thread halts, an exception the
;;;;                         runtime must take is pending, or MAX steps
;;;;                         -> the steps run
;;;;
;;;; and, for every model, (jvm-insn-length cpu insn) the bytes of the
;;;; instruction at pc: the table's (optab.lisp), the switches' from their
;;;; padding and tables ([JVMS21] 6.5.tableswitch, 6.5.lookupswitch).
;;;;
;;;; A step reads the instruction word at pc, sets npc past the
;;;; instruction, runs it, and with no exception pending moves pc to npc
;;;; (a branch wrote npc). An exception leaves pc at the instruction
;;;; (docs/norm.md topic 3); DELIVER (object.lisp) then turns the virtual
;;;; machine's own exceptions and athrow into a search of the exception
;;;; tables ([JVMS21] 2.10), and leaves the others pending for the runtime
;;;; (+EXC-UNRESOLVED+, +EXC-NATIVE+, +EXC-BLOCK+, +EXC-REFUSED+,
;;;; +EXC-ILLEGAL+).

(in-package :isa.jvm)

;; the delivery of an exception: none yet, the exception stays pending
;; with pc at the instruction (object.lisp replaces it with the search of
;; the exception tables)
(defmacro deliver () nil)

(defun jvm-illegal (cpu insn)
  (declare (type jvm cpu) (ignore insn))
  (with-isa (jvm) (raise :illegal)))

;; the 48-bit instruction word at address A
(defmacro jvm-fetch (a)
  (let ((g (gensym "A")))
    `(let ((,g ,a))
       (logior ,@(loop for k below 6 collect `(ash (mem 8 (+ ,g ,k)) ,(* 8 (- 5 k))))))))

;; the bytes before a switch's first 4-byte operand: 0 to 3, so that it
;; is "a multiple of four bytes from the start of the current method"
;; [JVMS21] 6.5.tableswitch
(defmacro switch-pad () `(wrap 2 (- 3 (wrap 32 (- (insn-pc) (reg cb))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; the opcodes by their length: ((length opcode ...) ...), the switches apart
  (defun jvm-length-groups (wide)
    (let ((h nil))
      (dolist (o (jvm-optab) (sort h #'< :key #'car))
        (when (and (eq (and (jvm-op-wide o) t) wide)
                   (not (member (jvm-op-mnemonic o) '(tableswitch lookupswitch))))
          (let* ((l (jvm-op-length o)) (c (assoc l h)))
            (if c (push (jvm-op-opcode o) (cdr c)) (push (list l (jvm-op-opcode o)) h))))))))

(defmacro define-jvm-length ()
  `(defun jvm-insn-length (cpu insn)
     (declare (type jvm cpu) (type (unsigned-byte 48) insn))
     (with-isa (jvm)
       (case (ldb (byte 8 40) insn)
         (#xaa (let ((p (+ (insn-pc) 1 (switch-pad))))                   ; tableswitch: default low high offsets
                 (wrap 32 (+ 1 (switch-pad) 12
                             (* 4 (+ 1 (- (sext 32 (mem 32 (+ p 8))) (sext 32 (mem 32 (+ p 4))))))))))
         (#xab (let ((p (+ (insn-pc) 1 (switch-pad))))                   ; lookupswitch: default npairs pairs
                 (wrap 32 (+ 1 (switch-pad) 8 (* 8 (mem 32 (+ p 4)))))))
         (#xc4 (case (ldb (byte 8 32) insn)
                 ,@(mapcar (lambda (c) `(,(cdr c) ,(car c))) (jvm-length-groups t))
                 (otherwise 2)))
         ,@(mapcar (lambda (c) `(,(cdr c) ,(car c))) (jvm-length-groups nil))
         (otherwise 1)))))

(define-jvm-length)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun jvm-sym (m suffix)
    (intern (concatenate 'string (symbol-name m) "-" suffix) :isa.jvm))

  (defun jvm-cpu-forms (m)
    (let ((isa (jvm-model-isa m)))
      `((define-executor ,(jvm-sym isa "EXECUTE") ,isa :illegal jvm-illegal)
        (define-decoder ,(jvm-sym isa "DECODE") ,isa)
        (defun ,(jvm-sym isa "STEP") (cpu)
          (declare (type jvm cpu))
          (with-isa (,isa)
            (let ((insn (jvm-fetch (insn-pc))))
              (step-begin (jvm-insn-length cpu insn))
              (,(jvm-sym isa "EXECUTE") cpu insn)
              (if (= (jvm-exc cpu) 0)
                  (step-end)
                  (deliver))))
          nil)
        (defun ,(jvm-sym isa "RUN") (cpu max)
          (declare (type jvm cpu) (type (unsigned-byte 32) max))
          (let ((n 0))
            (declare (type (unsigned-byte 32) n))
            (loop
              (when (or (/= (jvm-halt cpu) +halt-run+) (/= (jvm-exc cpu) 0) (>= n max)) (return n))
              (,(jvm-sym isa "STEP") cpu)
              (setq n (+ n 1)))))))))

(defmacro define-jvm-cpus ()
  `(progn ,@(loop for m in (jvm-models) append (jvm-cpu-forms m))))

(define-jvm-cpus)
