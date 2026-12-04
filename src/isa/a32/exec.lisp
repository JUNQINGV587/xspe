;;;; exec.lisp - AArch32 as a guest: the executors, the decoders, the step with its IT block, and the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.a32)

(defun arm-illegal (cpu insn)
  (declare (type arm cpu) (ignore insn))
  (with-isa (a32) (raise :illegal)))

(define-executor a32-execute a32 :illegal arm-illegal)
(define-executor t32-execute t32 :illegal arm-illegal)
(define-executor t16-execute t16 :illegal arm-illegal)
(define-decoder a32-decode a32)
(define-decoder t32-decode t32)
(define-decoder t16-decode t16)

;; A word with cond 1111 is the unconditional space's (Arm ARM F4.1): the
;; encodings that fix bits 31-28 to 1111. The decoder of all of A32 can
;; take a conditional encoding for one, when the two fix as many bits (TST
;; (immediate) and VHSUB), and that encoding's cond 1111 is UNDEFINED; so
;; the step decodes such a word among the unconditional encodings alone.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun a32-uncond-insns ()
    (remove-if-not (lambda (i) (and (= (ldb (byte 4 28) (insn-mask i)) 15) (= (ldb (byte 4 28) (insn-match i)) 15)))
                   (isa-insn-list 'a32))))
(defmacro define-a32-uncond ()
  `(progn
     (defun a32-uncond-execute (cpu insn)
       (declare (type arm cpu) (type (unsigned-byte 32) insn))
       ,(decode-tree (a32-uncond-insns) 0 (lambda (i) `(,(insn-fn i) cpu insn)) '(arm-illegal cpu insn)))
     (defun a32-uncond-decode (insn)
       (declare (type (unsigned-byte 32) insn))
       ,(decode-tree (a32-uncond-insns) 0 (lambda (i) (insn-index i)) -1))))
(define-a32-uncond)

;; One instruction of the set CPSR.T selects (Arm ARM E1.2). A32: the word
;; at the pc, which must be word-aligned (a BX to an A32 address with bit 1
;; set leaves one that is not: the fetch raises :alignment, the PC
;; alignment fault). Thumb: a first halfword whose bits 15-11 are 11101,
;; 11110 or 11111 starts a 32-bit instruction (Arm ARM F3.1), the second
;; halfword its low bits. After a Thumb instruction that ran in an IT block
;; (ITSTATE<3:0> not 0 before it), the step advances ITSTATE
;; (AArch32_ITAdvance): IT itself runs outside one, so the ITSTATE it
;; writes is kept for the next instruction; an instruction that raises
;; leaves it, as the rest of the state.
;; AArch32_ITAdvance: ITSTATE after an instruction of an IT block (its
;; ITSTATE IT, ITSTATE<3:0> not 0): the block ends after the last, else the
;; mask moves up by one. The step and the recompiler (which follows the IT
;; block when it translates) share it.
(defun it-advance (it)
  (declare (type (unsigned-byte 8) it))
  (if (= (logand it 7) 0) 0 (logior (logand it #xE0) (logand (ash it 1) 31))))

;; does a Thumb halfword HW start a 32-bit instruction? Bits 15-11 11101,
;; 11110 or 11111 (Arm ARM F3.1), on a model with Thumb-2; before ARMv6T2
;; every Thumb instruction is a halfword, BL's and BLX's halves too
;; (arch.lisp, :bl-halves). A constant of the model: the step and the
;; recompiler's fetch share it.
(defmacro thumb32-first-p (hw)
  (if (model-has-all (isa-model 'a32) '(:thumb2)) `(>= (ash ,hw -11) #b11101) nil))

;; one instruction (ARM-STEP's body)
(defmacro arm-step-insn ()
  `(let ((pc (arm-pc cpu)))
      (if (= (reg-field cpsr thumb) 0)
          (if (/= (logand pc 3) 0)
              (raise :alignment)
              (let ((insn (mem 32 pc)))
                (step-begin 4)
                (if (= (ash insn -28) 15) (a32-uncond-execute cpu insn) (a32-execute cpu insn))
                (when (= (arm-exc cpu) 0) (step-end))))
          (let* ((hw (mem 16 pc)) (it (itstate)) (in-block (/= (logand it 15) 0)))
            (if (thumb32-first-p hw)
                (let ((insn (logior (ash hw 16) (mem 16 (wrap 32 (+ pc 2))))))
                  (step-begin 4)
                  (t32-execute cpu insn))
                (progn
                  (step-begin 2)
                  (t16-execute cpu hw)))
            (when (= (arm-exc cpu) 0)
              (when in-block
                (set-itstate (it-advance it)))
              (step-end))))))

;; a privileged model (mode.lisp) takes a pending FIQ or IRQ instead of the
;; instruction: the interrupt is the step. Halted (a wait for interrupt,
;; ARM-HALTED), it runs nothing until the IRQ or FIQ line is 1, which
;; wakes it whether or not CPSR.I or F masks it ([ARMARM7] B1.8.13)
(defun arm-step (cpu)
  (declare (type arm cpu))
  (with-isa (a32)
    (feature-case
      (:privileged
       (unless (and (= (arm-halted cpu) 1) (= (logior (arm-irq-line cpu) (arm-fiq-line cpu)) 0))
         (setf (arm-halted cpu) 0)
         (when (= (arm-take-interrupt cpu) 0) (arm-step-insn))))
      (t (arm-step-insn)))))

;; step until pc = STOP, an exception, or MAX steps; -> the steps run
(defun arm-run (cpu stop max)
  (declare (type arm cpu) (type (unsigned-byte 32) stop) (type (unsigned-byte 32) max))
  (let ((n 0))
    (declare (type (unsigned-byte 32) n))
    (loop
      (when (or (= (arm-pc cpu) stop) (/= (arm-exc cpu) 0) (>= n max)) (return n))
      (arm-step cpu)
      (setq n (+ n 1)))))
