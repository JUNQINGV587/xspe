;;;; loop.lisp - the NES's run loop: an instruction at a time, a frame at a time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 2A03 steps (src/isa/m6502/exec.lisp: an instruction, an interrupt
;;;; sequence, the reset sequence or a jammed cycle) and its bus's cycles move
;;;; the PPU and the APU (mem.lisp): nothing runs ahead of it. A frame ends at
;;;; VBlank's start (ppu.lisp); then the host's pads are read onto the
;;;; controllers. A JAM opcode halts the CPU, as on the console, until a reset.

(in-package :sys.nes)

(defun nes-step (cpu)
  (declare (type m6502 cpu))
  (isa.m6502::rp2a03-step cpu)
  (setq *insns* (wrap 64 (+ *insns* 1)))
  nil)

(defun nes-run ()
  "run until a frame ends or a limit stops it"
  (let ((cpu *cpu*))
    (declare (type m6502 cpu))
    (loop
      (when (or (/= *nes-stop* 0) (/= *frame-done* 0)) (return))
      (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*))
        (setq *nes-stop* 1)
        (return))
      (nes-step cpu)
      (when (/= (m6502-exc cpu) 0)
        (say 0 "run: the 2A03 stopped at " (hex (m6502-pc cpu) 4) ": an opcode the description refuses")
        (setq *nes-stop* 2)
        (return)))
    (when (/= *frame-done* 0)
      (setq *frame-done* 0)
      (pad-set 0 (logand (host-pad-state 0) #xFFFF))
      (pad-set 1 (logand (host-pad-state 1) #xFFFF))
      (cart-save))
    (when (and (/= *frame-limit* 0) (>= *frames* *frame-limit*))
      (setq *nes-stop* 1))
    nil))
