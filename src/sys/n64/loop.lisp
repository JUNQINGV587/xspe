;;;; loop.lisp - the N64's run loop: the CPU's steps, Count, the RSP in step, the devices' events, interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From [AETHER64] src/core/n64.c (n64_step, n64_run_frame), include/
;;;; aether64/n64.h (n64_advance) and src/core/scheduler.c
;;;; (sched_dispatch).
;;;;
;;;; A step: an interrupt the CPU can take is taken (vr4300-interrupt-p,
;;;; vr4300-take-interrupt: the MI's line is Cause.IP2, mi.lisp; Count's
;;;; match IP7), else instructions run (CPU-STEPS: one, vr4300-step, or a
;;;; recompiled block; an exception one leaves in mips-exc is taken,
;;;; vr4300-take-exception, and one that the description refuses,
;;;; +exc-unsupported+, stops the run); then *CPI* PClocks per instruction
;;;; pass: Count advances (vr4300-count), the RSP runs as many (sp.lisp),
;;;; and the
;;;; events due run (RUN-EVENTS), each with *NOW* at its own deadline, in
;;;; the order of their deadlines. The RDP runs when its list's end is
;;;; written (dp.lisp), from the CPU or the RSP.
;;;;
;;;; Not described (a gap): the VR4300's cycles per instruction (its
;;;; pipeline, cache misses, the multiplier's and FPU's latencies). Each
;;;; instruction takes *CPI* PClocks (--cpi, 1 by default), so time runs
;;;; at the instruction count, not the console's.
;;;;
;;;; LLE only: nothing.

(in-package :sys.n64)

;;; ---- the RSP on its own thread (rspthr.lisp): its unit's turns, and the CPU's side -------------------

;; src/sched's hooks for the RSP's and the RDP's units (src/sched/hooks.lisp): a window given, a list given, is a
;; turn
(build-case
 (:threads-host
  (defun sched:os-unit-ready-p (u)
    (declare (type u32 u))
    (or (and (= u +rsp-unit+) (= *rsp-due* 1)) (and (= u +rdp-unit+) (= *rdp-due* 1))))
  (defun sched:os-unit-run (u max)
    (declare (type u32 u) (type u64 max) (ignore max))
    (cond ((= u +rsp-unit+)
           (let ((before *rsp-insns*))
             (declare (type u64 before))
             (rsp-run-cycles (wrap 32 *rsp-quota*))
             (- *rsp-insns* before)))
          ;; the list to its end, and on to where a writer took it meanwhile (RDP-APPEND); who reads the DP's
          ;; state waits for it (RDP-WAIT)
          ((= u +rdp-unit+)
           (let ((at *rdp-from*) (to 0) (prev 0) (n 0))
             (declare (type u32 at to prev) (type u64 n))
             (loop
               (sched:host-sched-lock)
               (setq to *rdp-to*)
               (sched:host-sched-unlock)
               (when (>= at to) (return))
               (setq *rdp-seen* to prev at)
               (setq at (rdp-process *rdp* at to 0) n (+ n 1) *dpc-current* at)
               ;; no command completed: the rest waits for its end to be written
               (when (= at prev) (return)))
             n))
          (t 0)))
  (defun sched:os-unit-end (u n)
    (declare (type u32 u) (type u64 n) (ignore n))
    (cond ((= u +rsp-unit+)
           (setq *rsp-due* 0 *rsp-windows* (+ *rsp-windows* 1))
           (sched::host-sched-signal sched:thread-max))
          ;; the CPU's thread and the RSP's may each wait for it
          ;; a list a writer took further after the turn's last look: another turn (the lock is held)
          ((= u +rdp-unit+)
           (if (> *rdp-to* *rdp-seen*)
               (setq *rdp-from* *dpc-current*)
               (progn (setq *rdp-due* 0 *rdp-lists* (+ *rdp-lists* 1))
                      (sched::host-sched-signal sched:thread-max)
                      (sched::host-sched-signal (sched::unit-who +rsp-unit+))))))
    nil))
 (t nil))

(defun rdp-submit (from to)
  "a list from RDRAM, FROM to TO, to the RDP's thread (dp.lisp, DP-PROCESS): the writer goes on. The RDP is
   at rest: its writer waited for it before touching the DP's registers"
  (declare (type u32 from to))
  (sched:host-sched-lock)
  (setq *rdp-from* from *rdp-to* to *rdp-due* 1)
  (sched:sched-unit-wake +rdp-unit+)
  (sched:host-sched-unlock)
  nil)

(defun rdp-append (p v)
  "a write of DPC_END that goes on with the list the RDP's own thread runs (no new start, not frozen, from
   RDRAM, further than it was): taken under the machine lock, the list to V, and the writer does not wait ->
   T; else NIL (the write waits for the RDP and is made as in step)"
  (declare (type u32 p v))
  (if (and (rsp-threaded-p) (= (ash (logand p #x1F) -2) 1))
      (let ((done nil) (end (logand v #x00FFFFF8)))
        (sched:host-sched-lock)
        (when (and (= *rdp-due* 1) (= (logand *dpc-status* (logior dpc-start-valid dpc-freeze dpc-xbus)) 0)
                   (> end *rdp-to*))
          (setq *dpc-end* end *rdp-to* end done t
                *dpc-status* (logior *dpc-status* dpc-pipe-busy dpc-start-gclk)))
        (sched:host-sched-unlock)
        done)
      nil))

(defun rdp-wait ()
  "the calling thread (the CPU's or the RSP's): the RDP's list ended"
  (sched:host-sched-lock)
  (let ((me (sched:host-sched-self)))
    (declare (type u32 me))
    (loop while (= *rdp-due* 1) do (sched::host-sched-wait me 0)))
  (sched:host-sched-unlock)
  nil)

(defun rsp-take ()
  "what the RSP's finished window left the CPU (header), on the CPU's thread"
  (dotimes (l 6)
    (let ((op (aref *rsp-mi* l)))
      (unless (= op 0)
        (setf (aref *rsp-mi* l) 0)
        (if (= op 1) (mi-raise l) (mi-clear l)))))
  (if (= *rsp-lines-full* 1)
      (dotimes (k (ash *rdram-size* -8)) (code-write (ash k 8)))
      (dotimes (k *rsp-nlines*) (code-write (aref *rsp-line* k))))
  (setq *rsp-nlines* 0 *rsp-lines-full* 0)
  (when (= *rsp-hle-take* 1)
    (setq *rsp-hle-take* 0)
    (sched-in ev-sp-task 1))
  (when (= *rdp-dp-line* 1)
    (setq *rdp-dp-line* 0)
    (mi-raise +mi-dp+))
  nil)

(defun rsp-wait ()
  "the CPU's thread: the RSP's window and the RDP's list ended, what they left taken"
  (sched:host-sched-lock)
  (loop while (or (= *rsp-due* 1) (= *rdp-due* 1)) do (sched::host-sched-wait sched:thread-max 0))
  (sched:host-sched-unlock)
  (rsp-take))

(defun rsp-edge ()
  "the CPU's time reached an edge: the RSP's window ended, and it gets the PClocks since the last edge
   unless it is halted (or waits for the HLE), which runs none"
  (rsp-wait)
  (let ((from *rsp-given*))
    (declare (type u64 from))
    (setq *rsp-given* *now* *rsp-edge* (+ *now* +rsp-window+))
    (unless (or (= *now* from) (/= (logand *sp-status* sp-halt) 0) (build-case (:n64-gfx (= *rsp-hle* 1)) (t nil)))
      (sched:host-sched-lock)
      (setq *rsp-from* from *rsp-quota* (- *now* from) *rsp-due* 1)
      (sched:sched-unit-wake +rsp-unit+)
      (sched:host-sched-unlock)))
  nil)

(defun rsp-thread-start ()
  "at the boot: in a run on host threads, the RSP's host thread (started once, parked until its first
   window); a host that starts none keeps the RSP in step on the CPU's thread, said"
  (setq *rsp-thread* 0)
  (build-case
   (:threads-host
    (when (sched:sched-host-mode-p)
      (setq sched:*sched-stop* sched:sched-stop-running *rsp-given* *now* *rsp-edge* (+ *now* +rsp-window+))
      (sched:host-sched-lock)
      ;; the RSP's thread and the RDP's, both or neither
      (dotimes (u 2)
        (when (and (= (aref sched:*unit-host* u) 0) (>= (sched::host-sched-start (sched::unit-who u)) 0))
          (setf (aref sched:*unit-host* u) 1)))
      (setq *rsp-thread* (if (and (= (aref sched:*unit-host* +rsp-unit+) 1) (= (aref sched:*unit-host* +rdp-unit+) 1))
                             1
                             2))
      (sched:host-sched-unlock)
      (when (= *rsp-thread* 2)
        (say 0 "n64: the host started no threads for the RSP and the RDP: they run in step on the CPU's thread"))))
   (t nil))
  nil)

(defun run-event (slot)
  (declare (type u8 slot))
  (case slot
    (0 (vi-line-event))
    (1 (pi-dma-event))
    (2 (pi-io-event))
    (3 (si-dma-event))
    (4 (ai-buffer-event))
    ;; the HLE's task changes the SP's and MI's registers: the RSP's window first ends (rspthr.lisp)
    (t (rsp-sync) (rsp-hle-finish)))
  nil)

(defun n64-limits ()
  (when (or (and (/= *frame-limit* 0) (>= *frames* *frame-limit*))
            (and (/= *insn-limit* 0) (>= *insns* *insn-limit*)))
    (when (= *n64-stop* 0) (setq *n64-stop* 1)))
  nil)

(declaim (type u64 *trace-at* *trace-left*))
(defparameter *trace-at* 0)             ; --trace-at: the instruction count the trace starts at
(defparameter *trace-left* 0)           ; --trace: instructions still to print

(defun trace-line (cpu)
  "the instruction about to run: count, pc, its word (through vr4300-vtop), the pending exception"
  (let* ((pc (mips-pc cpu)) (p (vr4300-vtop cpu (wrap 64 (sext 32 pc)))))
    (say 0 "trace " (udec *insns*) " pc " (hex pc 8) " insn "
         (hex (if (< p #x100000000) (mips-bus-read32 (wrap 32 p)) 0) 8)
         " sr " (hex (aref (mips-cop0 cpu) 12) 8) " cause " (hex (aref (mips-cop0 cpu) 13) 8)
         " bad " (hex (aref (mips-cop0 cpu) 8) 8) " ra " (hex (wrap 32 (aref (mips-gpr cpu) 31)) 8)))
  (setq *trace-left* (- *trace-left* 1))
  nil)

(defun n64-exception (cpu)
  "take the exception the CPU's last instruction left in mips-exc, if any"
  (declare (type mips cpu))
  (when (/= (mips-exc cpu) 0)
    (vr4300-take-exception cpu)
    ;; a thing the CPU's description refuses (said, src/isa/mips/README.md): a fault
    (when (= (mips-exc cpu) +exc-unsupported+) (setq *n64-stop* 3)))
  nil)

;; The instructions at the pc: at most (N64-BUDGET cpu CPI) of them, each
;; exception taken -> how many ran. The interpreter steps one; the recompiler
;; (src/rec/mips.lisp, loaded after this) redefines it to run a block,
;; which ends at the first exception.
(defun cpu-steps (cpu cpi)
  (declare (type mips cpu) (type u32 cpi) (ignore cpi))
  (vr4300-step cpu)
  (n64-exception cpu)
  1)

(defun n64-budget (cpu cpi)
  "the instructions the CPU may run before something it would see happens:
   the next event, Count's match with Compare (IP7), the limits, a trace"
  (declare (type mips cpu) (type u32 cpi))
  (let* ((cycles (if (> *next-event* *now*) (- *next-event* *now*) 1))
         (n (if (= cpi 1) cycles (ceiling cycles cpi)))
         ;; Count is half the PClocks (vr4300-count): the cycles to its match
         (old (wrap 32 (ash (mips-cycles cpu) -1)))
         (to (wrap 32 (- (aref (mips-cop0 cpu) 11) old))))
    (declare (type u64 cycles n) (type u32 old to))
    (when (/= to 0)
      (let ((c (- (* 2 to) (logand (mips-cycles cpu) 1))))
        (declare (type u64 c))
        (setq n (min n (max 1 (if (= cpi 1) c (ceiling c cpi)))))))
    (when (/= *insn-limit* 0)
      (setq n (min n (if (> *insn-limit* *insns*) (- *insn-limit* *insns*) 1))))
    (when (/= *trace-left* 0) (setq n 1))
    ;; the RSP on its own thread: the next edge (rspthr.lisp)
    (when (rsp-threaded-p)
      (let ((c (if (> *rsp-edge* *now*) (- *rsp-edge* *now*) 1)))
        (declare (type u64 c))
        (setq n (min n (if (= cpi 1) c (ceiling c cpi))))))
    (max 1 (min n #xFFFF))))

(defun n64-run ()
  "run the machine until a limit (*FRAME-LIMIT*, *INSN-LIMIT*): *N64-STOP* then says why"
  (let ((cpu *cpu*) (cpi *cpi*))
    (declare (type u32 cpi))
    (loop
      (when (/= *n64-stop* 0) (return))
      (when (and (/= *trace-left* 0) (>= *insns* *trace-at*)) (trace-line cpu))
      (let ((n 1))
        (declare (type u32 n))
        (if (vr4300-interrupt-p cpu)
            (vr4300-take-interrupt cpu)
            (setq n (cpu-steps cpu cpi)))
        ;; the time the N instructions took: Count, the RSP in step (or at the edges, on its own thread),
        ;; the events
        (vr4300-count cpu (* n cpi))
        (unless (rsp-threaded-p) (rsp-advance (* n cpi)))
        (setq *now* (+ *now* (* n cpi)) *insns* (+ *insns* n)))
      (when (and (rsp-threaded-p) (>= *now* *rsp-edge*)) (rsp-edge))
      (when (>= *now* *next-event*)
        (run-events)
        (n64-limits))
      (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*)) (n64-limits))))
  ;; the RSP caught up with the CPU, what it left taken: the run's caller sees the machine at one time
  (when (rsp-threaded-p)
    (rsp-edge)
    (rsp-wait))
  nil)
