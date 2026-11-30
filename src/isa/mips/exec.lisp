;;;; exec.lisp - MIPS as a guest: per model, the executor, decoder, step and run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after every file with DEFMIPS forms. For each model M of the build
;;;; (model.lisp) DEFINE-MIPS-CPUS defines
;;;;
;;;;   (M-execute cpu insn)  run INSN (decision tree over M's encodings)
;;;;   (M-decode insn)       its instruction's index in M, or -1
;;;;   (M-step cpu)          one instruction
;;;;   (M-run cpu stop max)  steps until pc = STOP, an exception, or MAX steps
;;;;
;;;; A step, as the R3000A and R5900 pipelines behave in program order
;;;; ([MIPSIV] 1.6 "Branch delay slot", [R3000] 2.5 "Load delay slot"):
;;;;   - the word at pc is fetched (a pc not word-aligned is an address error);
;;;;   - nnpc is set to npc + 4, jmp to 0, and the instruction runs: a taken
;;;;     branch writes nnpc (BRANCH-TO), a likely branch not taken skips its
;;;;     slot (NULLIFY);
;;;;   - a model with :load-delay then lets the load issued by the previous
;;;;     instruction land, unless this instruction wrote the same register
;;;;     (its write wins, as on the R3000A);
;;;;   - with no exception pending, pc <- npc, npc <- nnpc, and bd records
;;;;     whether the next instruction is a delay slot.
;;;; An exception is left in mips-exc with pc at the instruction (and bd
;;;; saying whether it is in a delay slot): the caller decides (a machine's
;;;; HLE or its coprocessor 0 exception entry, or a test). A model can add to
;;;; its step by defining the macros M-STEP-PRE and M-STEP-POST (no
;;;; arguments, CPU bound) in its own files, before this one: they run before
;;;; the fetch and after the instruction.

(in-package :isa.mips)

(defun mips-fetch (addr)
  "the instruction word at ADDR: 32 bits, little-endian"
  (declare (type (unsigned-byte 32) addr))
  (mips-load 32 addr))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mips-sym (m suffix)
    (intern (concatenate 'string (symbol-name m) "-" suffix) :isa.mips))

  (defun mips-hook (m suffix)
    (let ((s (mips-sym m suffix)))
      (if (macro-function s) (list (list s)) nil))))

(defmacro define-mips-cpu (m)
  (let ((isa (mips-model-isa m))
        (execute (mips-sym m "EXECUTE")) (decode (mips-sym m "DECODE"))
        (illegal (mips-sym m "ILLEGAL")) (step (mips-sym m "STEP")) (run (mips-sym m "RUN"))
        (delay (member :load-delay (getf (mips-model-plist m) :features))))
    `(progn
       (defun ,illegal (cpu insn)
         (declare (type mips cpu) (type (unsigned-byte 32) insn) (ignore insn))
         (setf (mips-exc cpu) +exc-illegal+))
       (define-executor ,execute ,isa :illegal ,illegal)
       (define-decoder ,decode ,isa)
       (defun ,step (cpu)
         (declare (type mips cpu))
         ,@(mips-hook m "STEP-PRE")
         (if (/= (wrap 2 (mips-pc cpu)) 0)
             (setf (mips-exc cpu) +exc-adel+)
             (let ((insn (mips-fetch (mips-pc cpu)))
                   ,@(when delay
                       '((r (mips-ldr cpu)) (v (mips-ldv cpu)) (old 0))))
               ,@(when delay
                   '((setf (mips-ldr cpu) 0)
                     (setq old (aref (mips-gpr cpu) r))))
               (setf (mips-nnpc cpu) (wrap 32 (+ (mips-npc cpu) 4)) (mips-jmp cpu) 0)
               (,execute cpu insn)
               ,@(when delay
                   ;; the load lands unless the instruction wrote its register
                   '((when (and (/= r 0) (= (aref (mips-gpr cpu) r) old))
                       (setf (aref (mips-gpr cpu) r) v))))
               ,@(mips-hook m "STEP-POST")
               (when (= (mips-exc cpu) 0)
                 (setf (mips-pc cpu) (mips-npc cpu)
                       (mips-npc cpu) (mips-nnpc cpu)
                       (mips-bd cpu) (mips-jmp cpu))))))
       ;; step until pc = STOP, an exception is pending, or MAX steps ran; ->
       ;; the number of steps (the contract of ppu-run, docs/rec.md)
       (defun ,run (cpu stop max)
         (declare (type mips cpu) (type (unsigned-byte 32) stop max))
         (let ((n 0))
           (declare (type (unsigned-byte 32) n))
           (loop
             (when (or (= (mips-pc cpu) stop) (/= (mips-exc cpu) 0) (>= n max)) (return n))
             (,step cpu)
             (setq n (+ n 1))))))))

(defmacro define-mips-cpus ()
  `(progn ,@(mapcar (lambda (m) `(define-mips-cpu ,m)) (mips-models))))

(define-mips-cpus)

(defun mips-reset (cpu pc)
  "start CPU at PC: npc and nnpc follow it, nothing pending"
  (declare (type mips cpu) (type (unsigned-byte 32) pc))
  (setf (mips-pc cpu) pc
        (mips-npc cpu) (wrap 32 (+ pc 4))
        (mips-nnpc cpu) (wrap 32 (+ pc 8))
        (mips-bd cpu) 0 (mips-jmp cpu) 0 (mips-ldr cpu) 0 (mips-exc cpu) 0))
