;;;; ccplex.lisp - tests of the T210's CCPLEX (src/sys/nx/ccplex): the cores' release, the warm reset, the exclusive monitors' events, SEV.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Core 0 released as fusee releases it (tests/sys/nx/soc.lisp), its
;;;; program in TZRAM: the warm reset request of [AMS] exosphere
;;;; loader_stub start.s (mov x0, #3; msr rmr_el3, x0; wfi; llvm-mc's words,
;;;; LLVM 19.1.7). The monitors: a core's store into the granule another
;;;; core marks clears that mark and sets that core's event register
;;;; (ccplex.lisp's header). The expected values: those rules, by hand.

(in-package :sys.nx.ccplex)

(defun check (label got want)
  (if (equal got want)
      (format t "ok ~A~%" label)
      (error "FAIL ~A: got ~S, want ~S" label got want)))

(defconstant +all+ #xFFFFFFFF)
(defun w32 (pa v) (soc-write32 pa v +all+))

(defun release-core-0 (vector)
  (soc-reset)
  (ccplex-reset)
  (dolist (p '(0 15 14)) (w32 #x7000E430 (logior #x100 p)))
  (w32 #x60007040 1)
  (w32 #x6000C230 vector)
  (w32 #x6000C234 0)
  (w32 #x60006454 (logior 1 (ash 1 16) (ash 1 29))))

(defun test-warm-reset ()
  (w32 #x7C010000 #xD2800060)                ; mov x0, #3
  (w32 #x7C010004 #xD51EC040)                ; msr rmr_el3, x0
  (w32 #x7C010008 #xD503207F)                ; wfi
  (release-core-0 #x7C010000)
  (let ((c (aref *ccplex* 0)))
    (ccplex-step)
    (check "core 0 released: MPIDR core 0, the reset vector's first instruction run"
           (list (a64-mpidr c) (a64-pc c) (a64-el c)) '(#x80000000 #x7C010004 3))
    (check "core 1 still held" (aref *ccplex-insns* 1) 0)
    (ccplex-step)
    (check "msr rmr_el3: the request" (list (a64-warm-req c) (a64-pc c)) '(1 #x7C010008))
    (ccplex-step)
    (check "wfi with the request: warm reset at the reset vector" (list (a64-warm-req c) (a64-wait c) (a64-pc c))
           '(0 0 #x7C010000))
    (w32 #x60006450 1)
    (ccplex-step)
    (check "held again: no step" (list (aref *ccplex-insns* 0) (a64-pc c)) '(3 #x7C010000))))

(defun mark (n pa)
  (let ((c (aref *ccplex* n)))
    (setf (a64-excl-on c) 1 (a64-excl-addr c) pa (a64-event c) 0)))

(defun excl-event (n)
  (let ((c (aref *ccplex* n)))
    (list (a64-excl-on c) (a64-event c))))

(defun test-monitors ()
  (soc-reset)
  (ccplex-reset)
  (mark 1 #x7C010108) (mark 2 #x7C010108) (mark 3 #x7C010148)
  (setq *soc-cpu* 0)
  (a64-bus-write32 #x7C010130 0 5)
  (check "core 0's store into the granule: cores 1 and 2 cleared, woken; core 3 (the next granule) not"
         (list (excl-event 1) (excl-event 2) (excl-event 3)) '((0 1) (0 1) (1 0)))
  (mark 1 #x7C010108)
  (setq *soc-cpu* 1)
  (a64-bus-write64 #x7C010100 0 7)
  (setq *soc-cpu* 0)
  (check "a core's own store: its mark kept, no event" (excl-event 1) '(1 0))
  (check "the store reached memory" (soc-read32 #x7C010100) 7)
  (dotimes (n 4) (setf (a64-event (aref *ccplex* n)) 0))
  (a64-send-event (aref *ccplex* 2))
  (check "SEV: every core's event register"
         (loop for n below 4 collect (a64-event (aref *ccplex* n))) '(1 1 1 1)))

(test-warm-reset)
(test-monitors)
