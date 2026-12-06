;;;; loop.lisp - the Game Boy's run loop: an instruction at a time, a frame at a time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SM83 steps (src/isa/sm83/exec.lisp: an instruction, an interrupt
;;;; served, or an M-cycle halted), and its bus's M-cycles move the devices
;;;; (mem.lisp): nothing runs ahead of it. A frame ends at the PPU's line 144, or
;;;; every 70224 dots with the LCD off (sched.lisp, ppu.lisp). At a frame's end
;;;; the host's pad is read onto the buttons and the cartridge's RAM is saved
;;;; when it changed (--saves). An opcode the description refuses stops the run,
;;;; said with its address; an illegal opcode locks the CPU, which then spends
;;;; its M-cycles idle, as the console's does.

(in-package :sys.gb)

(defun gb-step (cpu)
  (declare (type sm83 cpu))
  (sm83-step cpu)
  (setq *insns* (wrap 64 (+ *insns* 1)))
  nil)

(defun gb-run ()
  "run until a frame ends or a limit stops it"
  (let ((cpu *cpu*))
    (declare (type sm83 cpu))
    (loop
      (when (or (/= *gb-stop* 0) (/= *frame-done* 0)) (return))
      (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*))
        (setq *gb-stop* 1)
        (return))
      (gb-step cpu)
      (when (/= (sm83-exc cpu) 0)
        (say 0 "run: the SM83 stopped at " (hex (sm83-pc cpu) 4) ": an opcode the description refuses ("
             (hex (gb-peek8 (sm83-pc cpu)) 2) ")")
        (setq *gb-stop* 2)
        (return)))
    (when (/= *frame-done* 0)
      (setq *frame-done* 0)
      (pad-set (logand (host-pad-state 0) #xFFFF))
      (when (and (= *stopped* 1) (/= (joyp-nibble) #x0F))
        (setq *stopped* 0)
        (setf (sm83-halt cpu) 0))
      (cart-save))
    (when (and (/= *frame-limit* 0) (>= *frames* *frame-limit*))
      (setq *gb-stop* 1))
    nil))
