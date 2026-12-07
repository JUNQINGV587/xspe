;;;; loop.lisp - the Game Boy's run loop: an instruction at a time, a frame at a time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GBSM83 steps (src/isa/gbsm83/exec.lisp: an instruction, an interrupt
;;;; served, or an M-cycle halted), and its bus's M-cycles move the devices
;;;; (mem.lisp): nothing runs ahead of it. A frame ends at the PPU's line 144, or
;;;; every 70224 dots with the LCD off (sched.lisp, ppu.lisp). At a frame's end
;;;; the host's pad is read onto the buttons and the cartridge's RAM is saved
;;;; when it changed (--saves). An opcode the description refuses stops the run,
;;;; said with its address; an illegal opcode locks the CPU, which then spends
;;;; its M-cycles idle, as the console's does.

(in-package :sys.gb)

(defun gb-step (cpu)
  (declare (type gbsm83 cpu))
  (gbsm83-step cpu)
  (setq *insns* (wrap 64 (+ *insns* 1)))
  nil)

(defun gb-run ()
  "run until a frame ends or a limit stops it"
  (let ((cpu *cpu*))
    (declare (type gbsm83 cpu))
    (run-until-frame-end (*gb-stop* *frame-done* *insns* *insn-limit* *frames* *frame-limit*)
        (progn
          (gb-step cpu)
          (when (/= (gbsm83-exc cpu) 0)
            (say 0 "run: the GBSM83 stopped at " (hex (gbsm83-pc cpu) 4) ": an opcode the description refuses ("
                 (hex (gb-peek8 (gbsm83-pc cpu)) 2) ")")
            (setq *gb-stop* 2)
            (return)))
      (pad-set (logand (host-pad-state 0) #xFFFF))
      (when (and (= *stopped* 1) (/= (joyp-nibble) #x0F))
        (setq *stopped* 0)
        (setf (gbsm83-halt cpu) 0))
      (cart-save))))
