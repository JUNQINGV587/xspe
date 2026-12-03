;;;; loop.lisp - the N64's run loop: the CPU's steps, Count, the RSP's bursts, the devices' events, interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/core/n64.c (n64_step, n64_run_frame), include/
;;;; aether64/n64.h (n64_advance) and src/core/scheduler.c
;;;; (sched_dispatch).
;;;;
;;;; A step: an interrupt the CPU can take is taken (vr4300-interrupt-p,
;;;; vr4300-take-interrupt: the MI's line is Cause.IP2, mi.lisp; Count's
;;;; match IP7), else one instruction runs (vr4300-step); then *CPI*
;;;; PClocks pass: Count advances (vr4300-count), the RSP falls that much
;;;; further behind and catches up a burst at a time (sp.lisp), and the
;;;; events due run (RUN-EVENTS), each with *NOW* at its own deadline, in
;;;; the order of their deadlines. The RDP runs when its list's end is
;;;; written (dp.lisp), from the CPU or the RSP.
;;;;
;;;; LLE only: nothing.

(in-package :sys.n64)

(defun run-event (slot)
  (declare (type u8 slot))
  (case slot
    (0 (vi-line-event))
    (1 (pi-dma-event))
    (2 (pi-io-event))
    (3 (si-dma-event))
    (t (ai-buffer-event)))
  nil)

(defun run-events ()
  "every event due at *NOW*, in deadline order, each with *NOW* at its deadline; then *NOW* back"
  (let ((target *now*))
    (declare (type u64 target))
    (loop
      (let ((slot 255) (at ev-never))
        (declare (type u8 slot) (type u64 at))
        (dotimes (i ev-count)
          (when (and (<= (aref *ev-at* i) target) (< (aref *ev-at* i) at))
            (setq at (aref *ev-at* i) slot i)))
        (when (= slot 255) (return))
        (setf (aref *ev-at* slot) ev-never)
        (setq *now* at)
        (run-event slot)))
    (setq *now* target)
    (sched-recompute))
  nil)

(defun n64-limits ()
  (when (or (and (/= *frame-limit* 0) (>= *frames* *frame-limit*))
            (and (/= *insn-limit* 0) (>= *insns* *insn-limit*)))
    (when (= *n64-stop* 0) (setq *n64-stop* 1)))
  nil)

(defun n64-run ()
  "run the machine until a limit (*FRAME-LIMIT*, *INSN-LIMIT*): *N64-STOP* then says why"
  (let ((cpu *cpu*) (cpi *cpi*))
    (declare (type u32 cpi))
    (loop
      (when (/= *n64-stop* 0) (return))
      (if (vr4300-interrupt-p cpu)
          (vr4300-take-interrupt cpu)
          (vr4300-step cpu))
      (vr4300-count cpu cpi)
      (rsp-advance cpi)
      (setq *now* (+ *now* cpi) *insns* (+ *insns* 1))
      (when (>= *now* *next-event*)
        (run-events)
        (n64-limits))
      (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*)) (n64-limits))))
  nil)
