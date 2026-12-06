;;;; loop.lisp - the GameCube's run loop: interrupts taken, the Gekko's steps and exceptions, the devices' events.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A step: while MSR[EE] is set, a pending interrupt is taken first, the
;;;; external one (the PI's line: its causes with their mask, pi.lisp)
;;;; before the decrementer's ([DOLPHIN] PowerPC.cpp
;;;; CheckExternalExceptions); else the instruction at pc runs, and an
;;;; exception it raises is delivered to its vector (src/isa/ppc/oea.lisp
;;;; PPC-TAKE-EXCEPTION). Then *CPI* core cycles pass, and the events due
;;;; run (RUN-EVENTS), each with *NOW* at its own deadline. The run stops at
;;;; a limit (frames: present.lisp; instructions here) or a fault said by
;;;; whoever found it (*GC-STOP* 3).

(in-package :sys.gc)

(defun cpu-reset (cpu)
  "the Gekko's registers 0 (the machine has one, made once: no struct is made at run time)"
  (declare (type ppu cpu))
  (dotimes (i 32)
    (setf (aref (ppu-gpr cpu) i) 0 (aref (ppu-fpr cpu) i) 0 (aref (ppu-ps1 cpu) i) 0))
  (dotimes (i 1024) (setf (aref (ppu-spr cpu) i) 0))
  (dotimes (i 16) (setf (aref (ppu-sr cpu) i) 0))
  (setf (ppu-cr cpu) 0 (ppu-lr cpu) 0 (ppu-ctr cpu) 0 (ppu-xer cpu) 0 (ppu-fpscr cpu) 0 (ppu-pc cpu) 0
        (ppu-npc cpu) 0 (ppu-reserve-valid cpu) 0 (ppu-exc cpu) 0 (ppu-msr cpu) 0 (ppu-tbo cpu) 0
        (ppu-dec-tb cpu) 0)
  nil)

(defun gc-reset ()
  "power on: the CPU and the devices; memory (MEM1, ARAM, the locked cache) holds what it holds, 0 in a
   fresh process (the console's would be undefined)"
  (cpu-reset *cpu*)
  (setq *now* 0 *insns* 0 *frames* 0 *gc-stop* 0 *dec-pending* 0 *io-unknown-count* 0 *exc-said* 0)
  (dotimes (i 64) (setf (aref *io-unknown-seen* i) 0))
  (sched-reset)
  (pi-reset)
  (bus-reset)
  (exi-reset)
  (si-reset)
  (dsp-reset)
  (ai-reset)
  (di-reset)
  (gx-reset)
  (vi-reset)
  nil)

(defun run-event (slot)
  (declare (type u8 slot))
  (case slot
    (0 (vi-half-line-event))
    (1 (dec-event))
    (2 (aram-dma-event))
    (t (ai-event)))
  nil)

(defun take-interrupt (cpu)
  "an interrupt the CPU takes now -> 1, or 0 (none pending, or MSR[EE] clear)"
  (declare (type ppu cpu))
  (cond ((= (ldb (byte 1 15) (ppu-msr cpu)) 0) 0)
        ((pi-pending-p) (ppc-interrupt cpu #x500))
        ((= *dec-pending* 1) (setq *dec-pending* 0) (ppc-interrupt cpu #x900))
        (t 0)))

(declaim (type u32 *exc-said*))
(defparameter *exc-said* 0)

(defun say-exception (cpu)
  "with --log 2 or more: the first 32 exceptions the program raises, each with its instruction"
  (declare (type ppu cpu))
  (when (and (>= *fmt-verbose* 2) (< *exc-said* 32))
    (setq *exc-said* (+ *exc-said* 1))
    (say 2 "gc: exception " (udec (ppu-exc cpu)) " at " (hex (wrap 32 (ppu-pc cpu)) 8) " (word "
         (hex (ppc-bus-fetch32 (wrap 32 (ppu-pc cpu))) 8) "), msr " (hex (ppu-msr cpu) 8) ", lr "
         (hex (wrap 32 (ppu-lr cpu)) 8) ", r3 " (hex (wrap 32 (aref (ppu-gpr cpu) 3)) 8)))
  nil)

(defun gc-run ()
  "run the machine until *GC-STOP* says why it stopped"
  (let ((cpu *cpu*) (cpi *cpi*))
    (declare (type u32 cpi))
    (loop
      (when (/= *gc-stop* 0) (return))
      (when (= (take-interrupt cpu) 0)
        (ppu-step cpu)
        (unless (= (ppu-exc cpu) 0) (say-exception cpu) (ppc-take-exception cpu))
        (setq *insns* (+ *insns* 1)))
      (setq *now* (+ *now* cpi))
      (when (>= *now* *next-event*) (run-events))
      (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*) (= *gc-stop* 0))
        (setq *gc-stop* 1))))
  nil)
