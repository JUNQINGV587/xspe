;;;; exec.lisp - A64 as a guest: the executor, decoder, step and run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; el0: the step runs the instruction at the pc; one that raises leaves
;;;; its kind in A64-EXC for the machine, the pc on it.
;;;;
;;;; a57 (el.lisp, mmu.lisp): a step is, in this order, nothing while the
;;;; core waits in WFI or WFE and nothing wakes it (A64-WAKE); else an
;;;; interrupt pending and unmasked, taken (A64-TAKE-INTERRUPT); else the
;;;; Illegal State exception when PSTATE.IL is set (AArch64.CheckIllegalState);
;;;; else the fetch (a PC alignment fault or an Instruction Abort is taken)
;;;; and the instruction, whose exception, if it raises one, is taken
;;;; (A64-TAKE-RAISED). So A64-EXC is 0 after a step, but for a refusal
;;;; (+EXC-REFUSED+, A64-REFUSED), which stops A64-RUN.

(in-package :isa.a64)

(defun a64-illegal (cpu insn)
  (declare (type a64 cpu) (type (unsigned-byte 32) insn) (ignore insn))
  (with-isa (a64)
    (feature-case
      (:el3 (block a64-sem (raise :illegal) 0))
      (t (raise :illegal)))))

(define-executor a64-execute a64 :illegal a64-illegal)
(define-decoder a64-decode a64)

(defun a64-step (cpu)
  (declare (type a64 cpu))
  (with-isa (a64)
    (feature-case
      (:el3
       (block step
         (when (and (/= (a64-wait cpu) 0) (= (a64-wake cpu) 0)) (return-from step nil))
         (when (= (a64-take-interrupt cpu) 1) (return-from step nil))
         (when (= (bit-at (a64-pstate cpu) 20) 1)
           (a64-take cpu (a64-route-low cpu) 0 +ec-illegal-state+ 0 0 0 (a64-pc cpu))
           (return-from step nil))
         (let ((insn (a64-fetch cpu (a64-pc cpu))))
           (if (/= (a64-exc cpu) 0)
               (a64-take-raised cpu 0)
               (progn
                 (setf (a64-unpriv cpu) 0)
                 (step-begin)
                 (a64-execute cpu insn)
                 (if (= (a64-exc cpu) 0) (step-end) (a64-take-raised cpu insn)))))))
      (t
       (let ((insn (mem 32 (a64-pc cpu))))
         (step-begin)
         (a64-execute cpu insn)
         (when (= (a64-exc cpu) 0) (step-end)))))))

;; step until pc = STOP, an exception (in a57: a refusal), or MAX steps; -> the steps run
(defun a64-run (cpu stop max)
  (declare (type a64 cpu) (type (unsigned-byte 64) stop) (type (unsigned-byte 32) max))
  (let ((n 0))
    (declare (type (unsigned-byte 32) n))
    (loop
      (when (or (= (a64-pc cpu) stop) (/= (a64-exc cpu) 0) (>= n max)) (return n))
      (a64-step cpu)
      (setq n (+ n 1)))))
