;;;; exec.lisp - the SM83 as a guest: the opcodes made, executors, the step, interrupts, reset.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A step [PANDOCS] "Interrupts", "halt": a halted CPU wakes when a request
;;;; is pending (SM83-IRQ-PENDING), else spends one internal M-cycle; with
;;;; IME set and a request pending, the CPU serves one: IME cleared, two
;;;; internal M-cycles, pc's high byte pushed, then the lowest request of IE
;;;; and IF chosen and acknowledged (SM83-IRQ-ACK) and pc set to its vector
;;;; #x40 + 8n, pc's low byte pushed, one more internal M-cycle, 20 cycles.
;;;; The choice comes after the first push: a high byte pushed to IE (#xFFFF)
;;;; that leaves no request cancels the dispatch (pc #x0000, IF as it was),
;;;; one that clears the lowest request lets the next be taken, and a low
;;;; byte pushed to IE is too late to change it (mooneye-test-suite
;;;; acceptance/interrupts/ie_push). Then
;;;; the opcode is fetched at pc on the bus, npc set past it (not when HALT's
;;;; bug is pending: the byte is then read twice), the opcode run, pc moved to
;;;; npc, and EI's delay counted: IME is set after the instruction that follows
;;;; EI ("EI"). A locked CPU (an illegal opcode) spends an internal M-cycle.
;;;;
;;;; The machine (src/sys/gb, gbc) defines bus.lisp's functions again and
;;;; steps with SM83-STEP or SM83-RUN; sm83-cycles counts the T-cycles the
;;;; table gives each instruction (the machine counts its own in the bus
;;;; functions, one M-cycle each).

(in-package :isa.sm83)

(define-sm83-opcodes)

(defun sm83-illegal (cpu insn)
  (declare (type sm83 cpu) (type (unsigned-byte 8) insn) (ignore insn))
  (with-isa (sm83) (block sm83-sem (raise :not-described) 0)))

(define-executor sm83-execute sm83 :illegal sm83-illegal)
(define-executor sm83cb-execute sm83cb :illegal sm83-illegal)
(define-decoder sm83-decode sm83)

(defun sm83-serve (cpu)
  "serve the lowest pending request, chosen between the two bytes pushed (header)"
  (declare (type sm83 cpu))
  (with-isa (sm83)
    (let ((pc (sm83-pc cpu)))
      (setf (sm83-ime cpu) 0 (sm83-eidelay cpu) 0)
      (sm83-bus-idle) (sm83-bus-idle)
      (set-reg sp (wrap 16 (- (reg sp) 1))) (set-mem 8 (reg sp) (ash pc -8))
      (let ((p (sm83-irq-pending)))
        (if (= p 0)
            (setf (sm83-pc cpu) 0)
            (let ((n (if (/= (logand p 1) 0) 0 (if (/= (logand p 2) 0) 1 (if (/= (logand p 4) 0) 2
                                                                        (if (/= (logand p 8) 0) 3 4))))))
              (setf (sm83-pc cpu) (+ #x40 (* 8 n)))
              (sm83-irq-ack n))))
      (set-reg sp (wrap 16 (- (reg sp) 1))) (set-mem 8 (reg sp) (logand pc #xFF))
      (sm83-bus-idle)
      (setf (sm83-cycles cpu) (wrap 64 (+ (sm83-cycles cpu) 20)))
      nil)))

(defun sm83-step (cpu)
  "one instruction, or a request served, or one M-cycle halted (header)"
  (declare (type sm83 cpu))
  (with-isa (sm83)
    (block sm83-sem
      (when (or (= (sm83-locked cpu) 1) (/= (sm83-exc cpu) 0))
        (sm83-bus-idle)
        (setf (sm83-cycles cpu) (wrap 64 (+ (sm83-cycles cpu) 4)))
        (return-from sm83-sem 0))
      (when (= (sm83-halt cpu) 1)
        (if (= (sm83-irq-pending) 0)
            (progn (sm83-bus-idle)
                   (setf (sm83-cycles cpu) (wrap 64 (+ (sm83-cycles cpu) 4)))
                   (return-from sm83-sem 0))
            (setf (sm83-halt cpu) 0)))
      (when (and (= (sm83-ime cpu) 1) (/= (sm83-irq-pending) 0))
        (sm83-serve cpu)
        (return-from sm83-sem 0))
      (let ((w (mem 8 (sm83-pc cpu))))
        (step-begin)
        (when (= (sm83-haltbug cpu) 1)
          (setf (sm83-npc cpu) (sm83-pc cpu) (sm83-haltbug cpu) 0))
        (sm83-execute cpu w)
        (when (= (sm83-exc cpu) 0)
          (step-end)
          (case (sm83-eidelay cpu)
            (1 (setf (sm83-eidelay cpu) 2))
            (2 (setf (sm83-eidelay cpu) 0 (sm83-ime cpu) 1)))))
      0)))

(defun sm83-run (cpu max)
  "step until MAX steps, locked or refused -> the steps made"
  (declare (type sm83 cpu) (type (unsigned-byte 32) max))
  (let ((n 0))
    (declare (type (unsigned-byte 32) n))
    (loop while (and (< n max) (= (sm83-locked cpu) 0) (= (sm83-exc cpu) 0))
          do (sm83-step cpu) (setq n (+ n 1)))
    n))

(defun sm83-reset (cpu pc)
  "start at PC with nothing pending, halted or locked (the boot ROM sets the registers it sets)"
  (declare (type sm83 cpu) (type (unsigned-byte 16) pc))
  (setf (sm83-pc cpu) pc (sm83-npc cpu) pc (sm83-ime cpu) 0 (sm83-eidelay cpu) 0 (sm83-halt cpu) 0
        (sm83-haltbug cpu) 0 (sm83-locked cpu) 0 (sm83-exc cpu) 0 (sm83-refused cpu) 0)
  nil)
