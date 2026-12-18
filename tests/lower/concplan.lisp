;;;; concplan.lisp - Lowered C99 test for the zero-allocation Data-Oriented concurrency & sync solver
;;;; (conc-rt-table, conc-rt-state, cc-rt-pick-exec, cc-rt-pick-cluster, cc-rt-pick-sync, cc-rt-spin-budget,
;;;;  cc-rt-pick-lock, cc-rt-observe-sync, cc-rt-observe-lock in src/core/concplan.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

;; 1. Desktop Linux (6 homogeneous fast cores, low 2.7 us handoff, hardware timed-wait, 29 us mux)
(define-conc-host :rt-desktop
  :clusters ((0 :cores 6 :smt 2 :clock-mhz 5200 :l3-kib 32768 :capacity 1024))
  :affinity t
  :handoff-ns 2714 :handoff-p99-ns 6351
  :kernel-wait-ns 1352 :mux-late-ns 29000 :mux-p99-ns 108000
  :fiber-switch-ns 25 :spin-turn-ns 12 :mwait-turn-ns 40 :mwait-busy-permille 120
  :weak-cas-ns 15 :futex-wake-ns 1357 :oversub-penalty-ns 12000)

;; 2. Big.LITTLE mobile (3 clusters: 4 slow + 3 mid + 1 prime, 37.9 us handoff, 890 us p99)
(define-conc-host :rt-mobile
  :clusters ((0 :cores 4 :smt 1 :clock-mhz 1950 :l3-kib 2048 :capacity 384)
             (1 :cores 3 :smt 1 :clock-mhz 2600 :l3-kib 4096 :capacity 768)
             (2 :cores 1 :smt 1 :clock-mhz 3100 :l3-kib 8192 :capacity 1024))
  :affinity t
  :handoff-ns 37883 :handoff-p99-ns 889526
  :kernel-wait-ns 3752 :mux-late-ns 129354 :mux-p99-ns 1498657
  :fiber-switch-ns 35 :spin-turn-ns 18 :mwait-turn-ns 0
  :weak-cas-ns 20 :futex-wake-ns 18941 :oversub-penalty-ns 75000)

;; 3. Single-core / threadless host (handoff priced out at 1e9 ns)
(define-conc-host :rt-single
  :clusters ((0 :cores 1 :smt 1 :clock-mhz 100 :l3-kib 256 :capacity 256))
  :affinity nil
  :handoff-ns 1000000000 :handoff-p99-ns 1000000000
  :kernel-wait-ns 0 :mux-late-ns 0 :mux-p99-ns 55000
  :fiber-switch-ns 120 :spin-turn-ns 40 :mwait-turn-ns 0
  :weak-cas-ns 25 :futex-wake-ns 1000000000)

(define-concplan-rt-table init-rt-desktop :rt-desktop)
(define-concplan-rt-table init-rt-mobile  :rt-mobile)
(define-concplan-rt-table init-rt-single  :rt-single)

(defvar *rt-desktop* (make-conc-rt-table))
(defvar *rt-mobile*  (make-conc-rt-table))
(defvar *rt-single*  (make-conc-rt-table))
(defvar *rt-state*   (make-conc-rt-state))
(declaim (type conc-rt-table *rt-desktop* *rt-mobile* *rt-single*)
         (type conc-rt-state *rt-state*))

(defun check-eq (label got expect)
  (declare (type string label) (type u32 got expect))
  (when (/= got expect)
    (host-write-string "FAIL ")
    (host-write-string label)
    (host-write-string ": got ")
    (host-write-udec got)
    (host-write-string " expect ")
    (host-write-udec expect)
    (host-newline)
    (return-from check-eq 1))
  0)

(define-entry main "main" ()
  (let ((fails 0))
    (declare (type u32 fails))
    (init-rt-desktop *rt-desktop*)
    (init-rt-mobile  *rt-mobile*)
    (init-rt-single  *rt-single*)
    (cc-rt-state-reset *rt-state*)

    ;; 1. Execution model diversification: fiber vs thread vs M:N hybrid + deterministic override
    (let ((p-det   (cc-rt-pick-exec *rt-desktop* 4 100000 4 0 1))
          (p-micro (cc-rt-pick-exec *rt-desktop* 4 1500 16 0 0))
          (p-desk  (cc-rt-pick-exec *rt-desktop* 4 30000 4 0 0))
          (p-mob   (cc-rt-pick-exec *rt-mobile*  4 30000 4 0 0))
          (p-hyb   (cc-rt-pick-exec *rt-desktop* 12 25000 24 100 0))
          (p-sng   (cc-rt-pick-exec *rt-single*  4 100000 4 0 0)))
      (declare (type u32 p-det p-micro p-desk p-mob p-hyb p-sng))
      (setq fails (+ fails (check-eq "det-mode"   (cc-rt-exec-mode p-det)   +cc-exec-fiber+)))
      (setq fails (+ fails (check-eq "micro-mode" (cc-rt-exec-mode p-micro) +cc-exec-fiber+)))
      (setq fails (+ fails (check-eq "desk-mode"  (cc-rt-exec-mode p-desk)  +cc-exec-thread+)))
      (setq fails (+ fails (check-eq "mob-mode"   (cc-rt-exec-mode p-mob)   +cc-exec-hybrid+)))
      (setq fails (+ fails (check-eq "hyb-mode"   (cc-rt-exec-mode p-hyb)   +cc-exec-hybrid+)))
      (setq fails (+ fails (check-eq "single-mode" (cc-rt-exec-mode p-sng)  +cc-exec-fiber+)))
      (when (or (< (cc-rt-exec-workers p-hyb) 2) (> (cc-rt-exec-workers p-hyb) 6))
        (setq fails (+ fails 1))))

    ;; 2. Big.LITTLE heterogeneous cluster placement
    (setq fails (+ fails (check-eq "mob-cl-lat"  (cc-rt-pick-cluster *rt-mobile* +cc-role-latency+) 2)))
    (setq fails (+ fails (check-eq "mob-cl-comp" (cc-rt-pick-cluster *rt-mobile* +cc-role-compute+) 1)))
    (setq fails (+ fails (check-eq "mob-cl-io"   (cc-rt-pick-cluster *rt-mobile* +cc-role-io-wait+) 0)))

    ;; 3. Sync / wait diversification across all mechanisms
    (setq fails (+ fails (check-eq "sync-timed"  (cc-rt-pick-sync *rt-desktop* 2000 2200 0 1 1 0) +cc-sync-timed-wait+)))
    (setq fails (+ fails (check-eq "sync-spin"   (cc-rt-pick-sync *rt-mobile*  150 200 0 1 10 0)  +cc-sync-spin+)))
    (setq fails (+ fails (check-eq "sync-yield"  (cc-rt-pick-sync *rt-desktop* 5000 8000 2 1 1 0) +cc-sync-fiber-yield+)))
    (setq fails (+ fails (check-eq "sync-futex"  (cc-rt-pick-sync *rt-desktop* 500000 800000 0 1 1 0) +cc-sync-futex+)))
    (setq fails (+ fails (check-eq "sync-mux"    (cc-rt-pick-sync *rt-desktop* 200000 400000 0 16 1 1) +cc-sync-mux-wait+)))
    ;; Cross-platform divergence on identical waits:
    ;; 50 us -> timed-wait on desktop (12% busy mwaitx) vs spin on mobile (38 us handoff)
    ;; 80 us -> futex on desktop vs spin on mobile!
    (setq fails (+ fails (check-eq "sync-50us-desk" (cc-rt-pick-sync *rt-desktop* 50000 55000 0 1 1 0) +cc-sync-timed-wait+)))
    (setq fails (+ fails (check-eq "sync-80us-desk" (cc-rt-pick-sync *rt-desktop* 80000 85000 0 1 1 0) +cc-sync-futex+)))
    (setq fails (+ fails (check-eq "sync-80us-mob"  (cc-rt-pick-sync *rt-mobile*  80000 85000 0 1 1 0) +cc-sync-spin+)))

    ;; 4. Lock diversification
    (setq fails (+ fails (check-eq "lock-none"   (cc-rt-pick-lock *rt-desktop* 800 8 1)  +cc-lock-none+)))
    (setq fails (+ fails (check-eq "lock-weak"   (cc-rt-pick-lock *rt-desktop* 20 4 0)   +cc-lock-weak-cas+)))
    (setq fails (+ fails (check-eq "lock-strong" (cc-rt-pick-lock *rt-desktop* 900 16 0) +cc-lock-futex-strong+)))

    ;; 5. Dynamic EWMA runtime adaptation: short waits -> long waits, cold -> hot lock contention
    (let ((s-init (cc-rt-observe-sync *rt-mobile* *rt-state* 0 200 0 1 1 0))
          (s-end 0)
          (l-init (cc-rt-observe-lock *rt-desktop* *rt-state* 1 0 16 0))
          (l-end 0))
      (declare (type u32 s-init s-end l-init l-end))
      (setq fails (+ fails (check-eq "adapt-sync-init" s-init +cc-sync-spin+)))
      (dotimes (i 16)
        (setq s-end (cc-rt-observe-sync *rt-mobile* *rt-state* 0 1000000 0 1 1 0)))
      (setq fails (+ fails (check-eq "adapt-sync-end" s-end +cc-sync-futex+)))
      (setq fails (+ fails (check-eq "adapt-lock-init" l-init +cc-lock-weak-cas+)))
      (dotimes (i 16)
        (setq l-end (cc-rt-observe-lock *rt-desktop* *rt-state* 1 1 16 0)))
      (setq fails (+ fails (check-eq "adapt-lock-end" l-end +cc-lock-futex-strong+)))
      (when (< (ccrs-adapt-switches *rt-state*) 2)
        (setq fails (+ fails 1))))

    (if (= fails 0)
        (progn (host-write-string "PASS: lower_concplan verified in C99 (exec, cluster, 6 syncs, 3 locks, EWMA adapt)")
               (host-newline)
               0)
        fails)))
