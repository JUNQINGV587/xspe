;;;; exec.lisp - the PPU executor, decoder and step function.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after every file that defines PPU instructions. One step fetches
;;;; the word at pc (through the machine's PPC-BUS-FETCH32 with the ppc-bus
;;;; switch, bus.lisp), sets npc to pc + 4, runs the instruction
;;;; (a taken branch overwrites npc) and moves npc to pc. Exceptions are not
;;;; delivered here: the instruction leaves a code in (ppu-exc cpu), pc stays
;;;; at the faulting instruction, and the caller decides (the HLE has no
;;;; exception vectors to jump to). The caller clears ppu-exc to go on.

(in-package :isa.ppc)

(defun ppu-illegal (cpu insn)
  (declare (type ppu cpu) (type (unsigned-byte 32) insn) (ignore insn))
  (with-isa (ppu) (raise :illegal)))

(define-executor ppu-execute ppu :illegal ppu-illegal)
(define-decoder ppu-decode ppu)

;; the instruction word at pc: the machine's fetch with a bus (bus.lisp), else memory
(defmacro ppu-fetch ()
  (if *ppc-bus* '(ppc-bus-fetch32 (wrap 32 (insn-pc))) '(mem 32 (insn-pc))))

(defun ppu-step (cpu)
  (declare (type ppu cpu))
  (with-isa (ppu)
    (let ((insn (ppu-fetch)))
      (step-begin)
      (ppu-execute cpu insn)
      (when (= (ppu-exc cpu) 0)
        (step-end)))))

;; step until pc = stop, an exception is pending, or max steps ran;
;; returns the number of steps
(defun ppu-run (cpu stop max)
  (declare (type ppu cpu) (type (unsigned-byte 64) stop) (type (unsigned-byte 32) max))
  (let ((n 0))
    (loop
      (when (or (= (ppu-pc cpu) stop) (/= (ppu-exc cpu) 0) (>= n max)) (return n))
      (ppu-step cpu)
      (setq n (+ n 1)))))
