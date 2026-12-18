;;;; sched_conc.lisp - lowered C99 test for live core:concplan wiring in src/core/sched.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Lowered with hostweak.lisp (:threads-host, :weak-locks) and spinpriced.lisp (5240 MHz spin/mwaitx
;;;; prices) so the real SCHED C99 runtime exercises:
;;;;   1. Build-time spin/mwaitx table population + lazy HOST-WAIT-LATE calibration.
;;;;   2. Per-wait-kind syncpoint hints (PS3 LV2 / Horizon wait kinds), EWMA wait observation,
;;;;      bounded spin-before-futex budgets, heavy-tail spin-then-futex, long futex, and multi-waiter mux.
;;;;   3. Adaptive weak-CAS vs strong-futex lock-strategy switching under heavy contention, periodic
;;;;      re-probing (64-turn window), and automatic recovery back to weak-CAS when contention drops.
;;;;   4. Execution-mode resolution (hybrid M:N vs thread vs deterministic fiber invariant) and
;;;;      3-tier heterogeneous cluster affinity placement.

(in-package :sched)

(defun sc-fail (code)
  (declare (type (unsigned-byte 32) code))
  (host-write-string "FAIL ")
  (host-write-udec code)
  (host-newline)
  nil)

(defun sc-check (cond-p code)
  (declare (type (unsigned-byte 32) code))
  (unless cond-p (sc-fail code))
  nil)

(define-entry main "main" ()
  (sched-threads-reset)
  (sched-reset)

  ;; 1. Build-time priced spin/mwaitx + lazy calibration + initial weak-CAS mode
  (sc-check (> (ccrt-spin-turn-ns *sched-conc-table*) 0) 101)
  (sc-check (> (ccrt-mwait-turn-ns *sched-conc-table*) 0) 102)
  (sc-check (= *sched-conc-lock-mode* +cc-lock-weak-cas+) 103)
  (sc-check (= (sched-conc-try-weak-p) 1) 104)
  (sched-conc-calibrate)
  (sc-check (= *sched-conc-calibrated* 1) 105)

  ;; Pin deterministic desktop-like kernel/handoff prices after calibration check so policy assertions
  ;; are host-jitter-independent across machines
  (setf (ccrt-handoff-ns *sched-conc-table*) 2700
        (ccrt-handoff-p99-ns *sched-conc-table*) 11600
        (ccrt-kernel-wait-ns *sched-conc-table*) 1500
        (ccrt-mux-late-ns *sched-conc-table*) 5600
        (ccrt-mux-p99-ns *sched-conc-table*) 31100
        (ccrt-fiber-switch-ns *sched-conc-table*) 15
        (ccrt-weak-cas-ns *sched-conc-table*) 15
        (ccrt-futex-wake-ns *sched-conc-table*) 1500)

  ;; 2. Register OS syncpoint hints (mirroring LV2 / Horizon kinds):
  ;;    kind 4 = tight user-space mutex/futex (lw=4, non-mux)
  ;;    kind 5 = long condvar wait (lw=2, non-mux)
  ;;    kind 11 = multi-object event/handle mux (lw=2, fd-mux=1)
  (sched-conc-set-kind-hint 4 4 0)
  (sched-conc-set-kind-hint 5 2 0)
  (sched-conc-set-kind-hint 11 2 1)

  ;; Before any samples, untimed syncpoint spin budget is 0 (safe default: sleep until observed)
  (sc-check (= (sched-conc-sync-spin-budget 4) 0) 201)

  ;; Observe fast 400 ns syncpoint handovers on kind 4 -> selects spin or timed-wait with >0 bounded budget
  (let ((m4 0))
    (declare (type (unsigned-byte 32) m4))
    (dotimes (_ 8)
      (setq m4 (sched-conc-observe-wait 4 400 1)))
    (sc-check (or (= m4 +cc-sync-spin+) (= m4 +cc-sync-timed-wait+)) 202)
    (let ((b4 (sched-conc-sync-spin-budget 4)))
      (declare (type (unsigned-byte 64) b4))
      (sc-check (and (> b4 0) (<= b4 4000)) 203)))

  ;; Observe long 500 us waits on kind 5 -> selects futex and spin budget = 0
  (let ((m5 0))
    (declare (type (unsigned-byte 32) m5))
    (dotimes (_ 6)
      (setq m5 (sched-conc-observe-wait 5 500000 1)))
    (sc-check (= m5 +cc-sync-futex+) 204)
    (sc-check (= (sched-conc-sync-spin-budget 5) 0) 205))

  ;; Observe multi-waiter mux waits on kind 11 -> selects mux-wait
  (let ((m11 0))
    (declare (type (unsigned-byte 32) m11))
    (dotimes (_ 4)
      (setq m11 (sched-conc-observe-wait 11 500000 4)))
    (sc-check (= m11 +cc-sync-mux-wait+) 206)
    (sc-check (= (sched-conc-sync-spin-budget 11) 0) 207))

  ;; Heavy-tail workload on kind 3 (without mwaitx): 2 us median + 250 us tail spike -> spin-then-futex
  (let ((saved-mwait (ccrt-mwait-turn-ns *sched-conc-table*))
        (m3 0))
    (declare (type (unsigned-byte 32) saved-mwait m3))
    (setf (ccrt-mwait-turn-ns *sched-conc-table*) 0)
    (sched-conc-set-kind-hint 3 2 0)
    (dotimes (_ 6) (setq m3 (sched-conc-observe-wait 3 2000 1)))
    (setq m3 (sched-conc-observe-wait 3 250000 1))
    (dotimes (_ 10) (setq m3 (sched-conc-observe-wait 3 2000 1)))
    (sc-check (= m3 +cc-sync-spin-then-futex+) 208)
    (sc-check (> (sched-conc-sync-spin-budget 3) 0) 209)
    (setf (ccrt-mwait-turn-ns *sched-conc-table*) saved-mwait))

  ;; 3. Adaptive weak-CAS -> strong-futex under heavy contention + periodic re-probe + recovery
  (dotimes (_ 6)
    (sched-conc-observe-lock-turn 4 0 2))
  (sc-check (= *sched-conc-lock-mode* +cc-lock-weak-cas+) 301)
  (sc-check (= *sched-conc-weak-hits* 24) 302)

  ;; Heavy contention storm (32 waiters upgrading every turn) flips solver to strong-futex
  (dotimes (_ 16)
    (sched-conc-observe-lock-turn 0 1 32))
  (sc-check (= *sched-conc-lock-mode* +cc-lock-futex-strong+) 303)
  (sc-check (= *sched-conc-weak-upgrades* 16) 304)

  ;; Under strong-futex, 63 turns bypass weak-CAS directly to the lock, 64th turn re-probes
  (let ((bypasses 0) (reprobed 0))
    (declare (type (unsigned-byte 32) bypasses reprobed))
    (dotimes (_ 64)
      (if (= (sched-conc-try-weak-p) 0)
          (setq bypasses (+ bypasses 1))
          (setq reprobed (+ reprobed 1))))
    (sc-check (= bypasses 63) 305)
    (sc-check (= reprobed 1) 306)
    (sc-check (= *sched-conc-weak-bypasses* 63) 307))

  ;; Contention subsides -> re-probe observes uncontended weak hits and recovers back to weak-CAS
  (dotimes (_ 24)
    (sched-conc-observe-lock-turn 4 0 2))
  (sc-check (= *sched-conc-lock-mode* +cc-lock-weak-cas+) 308)
  (sc-check (= (sched-conc-try-weak-p) 1) 309)

  ;; 4. Heterogeneous 3-tier cluster placement & M:N hybrid execution resolution + deterministic invariant
  (setf (ccrt-nclusters *sched-conc-table*) 0
        (ccrt-affinity *sched-conc-table*) 1
        (ccrt-handoff-ns *sched-conc-table*) 37900
        (ccrt-handoff-p99-ns *sched-conc-table*) 120000)
  (sched-conc-set-cluster 0 2 1 3100 #x80 0)  ; prime core (CPU 7)
  (sched-conc-set-cluster 1 1 3 2600 #x70 0)  ; perf cores (CPUs 4..6)
  (sched-conc-set-cluster 2 0 4 1950 #x0F 0)  ; little cores (CPUs 0..3)
  (sc-check (= (ccrt-total-cores *sched-conc-table*) 8) 401)
  (sc-check (= (cc-rt-pick-cluster *sched-conc-table* +cc-role-latency+) 2) 402)
  (sc-check (= (cc-rt-pick-cluster *sched-conc-table* +cc-role-compute+) 1) 403)
  (sc-check (= (cc-rt-pick-cluster *sched-conc-table* +cc-role-io-wait+) 0) 404)

  ;; High-handoff 4 x 30 us workload -> M:N hybrid (2 workers x 2 fibers)
  (let ((hyb (sched-conc-select-exec 4 30000 4 0)))
    (declare (type (unsigned-byte 32) hyb))
    (sc-check (= (cc-rt-exec-mode hyb) +cc-exec-hybrid+) 405)
    (sc-check (= (cc-rt-exec-workers hyb) 2) 406)
    (sc-check (= (cc-rt-exec-fpw hyb) 2) 407))

  ;; Deterministic mode ALWAYS resolves to cooperative fiber execution (1 worker x 4 fibers)
  (let ((det (sched-conc-select-exec 4 30000 4 1)))
    (declare (type (unsigned-byte 32) det))
    (sc-check (= (cc-rt-exec-mode det) +cc-exec-fiber+) 408)
    (sc-check (= (cc-rt-exec-workers det) 1) 409)
    (sc-check (= (cc-rt-exec-fpw det) 4) 410))

  (host-write-string "lower_sched_conc: PASS")
  (host-newline)
  nil)

#-ctil (main)
