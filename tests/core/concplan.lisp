;;;; concplan.lisp - tests for declarative concurrency, fibering & syncpoint diversification (src/core/concplan.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Covers:
;;;;   1. Real src/hostisa/platform/{unix,android,android-tensor-g4,win32,dos}.lisp + wait/{io_uring,kevent,win32}.lisp
;;;;      + cpu.lisp + cputopo.lisp integration via hostisa-register-conc-host -> core:concplan-host-from-env
;;;;   2. Execution diversification: cooperative :fiber vs 1:1 OS :thread vs M:N :hybrid fibering across
;;;;      desktop, big.LITTLE mobile, single-core/threadless, and deterministic workloads
;;;;   3. Heterogeneous big.LITTLE cluster placement (:latency -> prime, :compute -> perf, :io-wait -> efficiency)
;;;;   4. All 6 sync/wait primitives (:spin, :timed-wait, :fiber-yield, :futex, :spin-then-futex, :mux-wait)
;;;;      including cross-platform divergence (desktop Linux vs Android Tensor G4) on identical wait workloads
;;;;   5. Lock diversification (:none, :weak-cas, :strong-futex) across fiber-only, cold, and hot contention
;;;;   6. Ahead-of-time :static vs :dynamic vs :hybrid regime partitioning
;;;;   7. Formal verifier CONCPLAN-VERIFY passing on all generated plans and catching 7 broken-plan classes

(in-package :core)

(defun cc-assert (cond msg &rest args)
  (unless cond
    (error "concplan test failed: ~?" msg args)))

(defun cc-check-ok (label host tasks syncs plan &key deterministic-p)
  (let ((r (concplan-verify host tasks syncs plan :deterministic-p deterministic-p)))
    (cc-assert (eq (car r) :ok) "~A: verify failed: ~S" label r)
    r))

;; ================================================================================================
;; 1. Register real measured hostisa + cputopo profiles
;; ================================================================================================
(format t "=== 1. Real hostisa + cputopo host profiles ===~%")

(let ((desktop-clusters '((0 :cores 6 :smt 2 :clock-mhz 5200 :l3-kib 32768 :capacity 1024)))
      (biglittle-clusters '((0 :cores 4 :smt 1 :clock-mhz 1950 :l3-kib 2048 :capacity 384)
                            (1 :cores 3 :smt 1 :clock-mhz 2600 :l3-kib 4096 :capacity 768)
                            (2 :cores 1 :smt 1 :clock-mhz 3100 :l3-kib 8192 :capacity 1024)))
      (win32-clusters '((0 :cores 4 :smt 1 :clock-mhz 3400 :l3-kib 8192 :capacity 1024)))
      (dos-clusters '((0 :cores 1 :smt 1 :clock-mhz 100 :l3-kib 256 :capacity 256))))
  ;; Desktop Linux: unix + io_uring + x86-64 + hardware timed-wait (mwaitx)
  (isel::hostisa-register-conc-host :desktop-uring 'isel::unix
                                    :wait-isa 'isel::wait-io_uring :host-cpu 'isel::x86-64
                                    :clusters desktop-clusters :affinity t
                                    :spin-turn-ns 12 :mwait-turn-ns 40 :mwait-busy-permille 120)
  ;; Desktop BSD/Unix: unix + kevent + x86-64 (ultra-low 3.6 us mux-wait, no mwaitx)
  (isel::hostisa-register-conc-host :desktop-kevent 'isel::unix
                                    :wait-isa 'isel::wait-kevent :host-cpu 'isel::x86-64
                                    :clusters desktop-clusters :affinity t
                                    :spin-turn-ns 12 :mwait-turn-ns 0)
  ;; Android Pixel 9 Tensor G4 (android.lisp + android-tensor-g4.lisp override loaded!)
  (isel::hostisa-register-conc-host :android-g4 'isel::android
                                    :host-cpu 'isel::arm64
                                    :clusters biglittle-clusters :affinity t
                                    :spin-turn-ns 18 :mwait-turn-ns 0)
  ;; Win32 4-core desktop
  (isel::hostisa-register-conc-host :win32-4c 'isel::win32
                                    :wait-isa 'isel::wait-win32 :host-cpu 'isel::x86-64
                                    :clusters win32-clusters :affinity t
                                    :spin-turn-ns 15 :mwait-turn-ns 0)
  ;; DOS single-core no-threads (handoff priced out at 1e9 ns)
  (isel::hostisa-register-conc-host :dos-1c 'isel::dos
                                    :host-cpu 'isel::x86-64
                                    :clusters dos-clusters :affinity nil
                                    :spin-turn-ns 40 :mwait-turn-ns 0))

;; Verify measured hostisa numbers flowed straight into core:concplan hosts
(cc-assert (= (getf (concplan-host :desktop-uring) :handoff-ns) 2714)
           "desktop-uring should inherit unix helper-handoff=2714 ns")
(cc-assert (= (getf (concplan-host :desktop-uring) :mux-late-ns) 29000)
           "desktop-uring should inherit wait-io_uring mux-wait=29000 ns")
(cc-assert (= (getf (concplan-host :desktop-kevent) :mux-late-ns) 3600)
           "desktop-kevent should inherit wait-kevent mux-wait=3600 ns")
(cc-assert (= (getf (concplan-host :android-g4) :handoff-ns) 37883)
           "android-g4 should inherit Tensor G4 helper-handoff=37883 ns")
(cc-assert (= (getf (concplan-host :android-g4) :total-cores) 8)
           "android-g4 should sum 4+3+1 = 8 physical cores")
(cc-assert (= (getf (concplan-host :dos-1c) :handoff-ns) 1000000000)
           "dos-1c should inherit priced-out handoff=1e9 ns")
(format t "  5 real hostisa+cputopo profiles registered and verified.~%")

;; ================================================================================================
;; 2. Execution model diversification: :fiber vs :thread vs :hybrid M:N
;; ================================================================================================
(format t "=== 2. Execution model diversification (:fiber vs :thread vs :hybrid) ===~%")

;; (2a) Deterministic mode ALWAYS forces :fiber + :none lock on any host
(let* ((tasks (list (make-conc-task :id 1 :role :latency :work-ns 100000 :switches 2 :label "main")
                    (make-conc-task :id 2 :role :compute :work-ns 100000 :switches 2 :label "worker")))
       (plan (concplan-solve :desktop-uring tasks nil :deterministic-p t)))
  (cc-check-ok "det-desktop" :desktop-uring tasks nil plan :deterministic-p t)
  (cc-assert (eq (getf plan :execution) :fiber) "deterministic must choose :fiber")
  (cc-assert (eq (getf plan :lock) :none) "deterministic must choose :none lock")
  (format t "  deterministic desktop -> ~S / ~S~%" (getf plan :execution) (getf plan :lock)))

;; (2b) Fine-grained high-switch workload: :fiber beats OS :thread even on desktop
(let* ((tasks (loop for i from 1 to 4
                    collect (make-conc-task :id i :role :compute :work-ns 1500 :switches 4 :label "micro")))
       (plan (concplan-solve :desktop-uring tasks nil)))
  (cc-check-ok "micro-desktop" :desktop-uring tasks nil plan)
  (cc-assert (eq (getf plan :execution) :fiber)
             "fine-grained 1.5 us tasks with 16 switches should pick :fiber, got ~S" (getf plan :execution))
  (format t "  micro tasks (desktop) -> ~S (savings ~D ns vs naive threads)~%"
          (getf plan :execution) (getf plan :savings-ns)))

;; (2c) Medium-grain 4-task workload (30 us each, 4 total switches):
;;      3-way cross-platform diversification on the EXACT same workload:
;;      Desktop Linux (2.7 us handoff)     -> 1:1 OS :thread (40.8 us)
;;      Android Tensor G4 (37.9 us handoff) -> M:N :hybrid 2x2 (98.0 us < 120.1 us fiber < 181.5 us 1:1 thread!)
;;      DOS 1-core                          -> :fiber (120.5 us)
(let* ((tasks (loop for i from 1 to 4
                    collect (make-conc-task :id i :role :compute :work-ns 30000 :switches 1 :label "mid")))
       (p-desk (concplan-solve :desktop-uring tasks nil))
       (p-and  (concplan-solve :android-g4 tasks nil))
       (p-dos  (concplan-solve :dos-1c tasks nil)))
  (cc-check-ok "mid-desktop" :desktop-uring tasks nil p-desk)
  (cc-check-ok "mid-android" :android-g4 tasks nil p-and)
  (cc-check-ok "mid-dos" :dos-1c tasks nil p-dos)
  (cc-assert (eq (getf p-desk :execution) :thread)
             "desktop 4x30us should pick :thread, got ~S" (getf p-desk :execution))
  (cc-assert (eq (getf p-and :execution) :hybrid)
             "android-g4 4x30us with 38us handoff should pick M:N :hybrid, got ~S" (getf p-and :execution))
  (cc-assert (eq (getf p-dos :execution) :fiber)
             "dos-1c must always pick :fiber, got ~S" (getf p-dos :execution))
  (format t "  4x30us tasks: desktop=~S, android-g4=~S (~Dx~D), dos=~S~%"
          (getf p-desk :execution) (getf p-and :execution)
          (getf p-and :workers) (getf p-and :fibers-per-worker) (getf p-dos :execution)))

;; (2d) Oversubscribed workload (12 tasks on 6-core desktop, 25 us each, 24 total switches):
;;      M:N :hybrid fibering beats BOTH serialized :fiber AND oversubscribed 1:1 :thread!
(let* ((tasks (loop for i from 1 to 12
                    collect (make-conc-task :id i :role :compute :work-ns 25000 :switches 2 :contend-permille 100)))
       (plan (concplan-solve :desktop-uring tasks nil)))
  (cc-check-ok "oversub-desktop" :desktop-uring tasks nil plan)
  (cc-assert (eq (getf plan :execution) :hybrid)
             "12 tasks on 6 cores should pick M:N :hybrid, got ~S" (getf plan :execution))
  (cc-assert (and (>= (getf plan :workers) 2) (<= (getf plan :workers) 6))
             "hybrid workers should be within [2..6], got ~D" (getf plan :workers))
  (cc-assert (> (getf plan :savings-ns) 0) "hybrid must save ns over naive 1:1 threads")
  (format t "  12 tasks on 6 cores -> :hybrid (~D workers x ~D fibers, savings ~D ns)~%"
          (getf plan :workers) (getf plan :fibers-per-worker) (getf plan :savings-ns)))

;; ================================================================================================
;; 3. Heterogeneous big.LITTLE cluster placement
;; ================================================================================================
(format t "=== 3. Big.LITTLE heterogeneous cluster placement ===~%")
(let* ((tasks (list (make-conc-task :id 1 :role :latency :work-ns 300000 :switches 1 :label "guest-cpu")
                    (make-conc-task :id 2 :role :compute :work-ns 300000 :switches 1 :label "coproc-a")
                    (make-conc-task :id 3 :role :compute :work-ns 300000 :switches 1 :label "coproc-b")
                    (make-conc-task :id 4 :role :io-wait :work-ns 300000 :switches 1 :label "io-helper")))
       (plan (concplan-solve :android-g4 tasks nil))
       (pls (getf plan :placements))
       (p1 (find 1 pls :key (lambda (x) (getf x :id))))
       (p2 (find 2 pls :key (lambda (x) (getf x :id))))
       (p4 (find 4 pls :key (lambda (x) (getf x :id)))))
  (cc-check-ok "biglittle-place" :android-g4 tasks nil plan)
  (cc-assert (eq (getf plan :execution) :thread)
             "heavy 4x300us tasks on 8-core android-g4 should pick :thread, got ~S" (getf plan :execution))
  (cc-assert (= (getf p1 :cluster) 2) "latency task must land on prime cluster 2, got ~D" (getf p1 :cluster))
  (cc-assert (= (getf p2 :cluster) 1) "compute task must land on mid perf cluster 1, got ~D" (getf p2 :cluster))
  (cc-assert (= (getf p4 :cluster) 0) "io-wait helper must land on efficiency cluster 0, got ~D" (getf p4 :cluster))
  (format t "  android-g4 placement: latency->cl~D, compute->cl~D, io-wait->cl~D~%"
          (getf p1 :cluster) (getf p2 :cluster) (getf p4 :cluster)))

;; ================================================================================================
;; 4. Sync / wait diversification across all 6 mechanisms + cross-platform divergence
;; ================================================================================================
(format t "=== 4. Sync / wait diversification (all 6 mechanisms) ===~%")
(let* ((syncs (list
                ;; s1: ultra-short 150 ns tight wait, no ready fibers -> :spin (on kevent without mwaitx)
                ;;     or :timed-wait (on desktop-uring with mwaitx!)
                (make-conc-sync :id 1 :wait-ns 150 :wait-p99-ns 200 :ready-fibers 0 :late-weight 10 :label "tight")
                ;; s2: 5 us wait with 2 ready sibling fibers -> :fiber-yield (automatic cooperative context switch!)
                (make-conc-sync :id 2 :wait-ns 5000 :wait-p99-ns 8000 :ready-fibers 2 :late-weight 1 :label "yieldable")
                ;; s3: 2 us median wait with heavy 200 us tail, no ready fibers -> :spin-then-futex!
                (make-conc-sync :id 3 :wait-ns 2000 :wait-p99-ns 200000 :ready-fibers 0 :late-weight 1 :label "heavy-tail")
                ;; s4: long 500 us wait, no ready fibers, 1 waiter -> :futex!
                (make-conc-sync :id 4 :wait-ns 500000 :wait-p99-ns 800000 :ready-fibers 0 :late-weight 1 :label "long-sleep")
                ;; s5: 8 concurrent fd-mux waits on kevent (3.6 us mux-late) -> :mux-wait!
                (make-conc-sync :id 5 :wait-ns 200000 :wait-p99-ns 400000 :ready-fibers 0 :waiters 8 :fd-mux-p t :label "fd-batch")
                ;; s6: 12 us wait (regime split: desktop Linux -> :futex, Android G4 -> :spin!)
                (make-conc-sync :id 6 :wait-ns 12000 :wait-p99-ns 15000 :ready-fibers 0 :late-weight 1 :label "cross-plat")))
       (tasks (list (make-conc-task :id 1 :role :compute :work-ns 100000 :switches 1)))
       (p-uring  (concplan-solve :desktop-uring tasks syncs))
       (p-kevent (concplan-solve :desktop-kevent tasks syncs))
       (p-and    (concplan-solve :android-g4 tasks syncs)))
  (cc-check-ok "sync-uring" :desktop-uring tasks syncs p-uring)
  (cc-check-ok "sync-kevent" :desktop-kevent tasks syncs p-kevent)
  (cc-check-ok "sync-android" :android-g4 tasks syncs p-and)
  (flet ((smech (plan id) (getf (find id (getf plan :syncs) :key (lambda (x) (getf x :id))) :mechanism)))
    (cc-assert (eq (smech p-kevent 1) :spin) "tight wait without mwaitx -> :spin, got ~S" (smech p-kevent 1))
    ;; On desktop-uring with mwaitx (busy=12%), a 2 us tight wait picks :timed-wait
    (let ((p-mw (concplan-solve :desktop-uring tasks
                                (list (make-conc-sync :id 10 :wait-ns 2000 :wait-p99-ns 2200 :ready-fibers 0 :late-weight 1)))))
      (cc-check-ok "sync-mwait" :desktop-uring tasks
                   (list (make-conc-sync :id 10 :wait-ns 2000 :wait-p99-ns 2200 :ready-fibers 0 :late-weight 1)) p-mw)
      (cc-assert (eq (smech p-mw 10) :timed-wait) "2us wait with mwaitx -> :timed-wait, got ~S" (smech p-mw 10)))
    (cc-assert (eq (smech p-uring 2) :fiber-yield) "ready fibers -> :fiber-yield, got ~S" (smech p-uring 2))
    (cc-assert (eq (smech p-and 2) :fiber-yield) "android ready fibers -> :fiber-yield, got ~S" (smech p-and 2))
    (cc-assert (eq (smech p-kevent 3) :spin-then-futex) "heavy tail -> :spin-then-futex, got ~S" (smech p-kevent 3))
    (cc-assert (eq (smech p-kevent 4) :futex) "long wait -> :futex, got ~S" (smech p-kevent 4))
    (cc-assert (eq (smech p-kevent 5) :mux-wait) "8-waiter fd batch on kevent -> :mux-wait, got ~S" (smech p-kevent 5))
    ;; Cross-platform divergence on identical 12 us wait (s6):
    (cc-assert (eq (smech p-kevent 6) :futex) "12us wait on desktop (2.7us handoff) -> :futex, got ~S" (smech p-kevent 6))
    (cc-assert (eq (smech p-and 6) :spin) "12us wait on android-g4 (37.9us handoff) -> :spin, got ~S" (smech p-and 6))
    (format t "  all 6 sync mechanisms + cross-platform divergence verified (12us: desktop=~S vs android=~S).~%"
            (smech p-kevent 6) (smech p-and 6))))

;; ================================================================================================
;; 5. Lock diversification (:none vs :weak-cas vs :strong-futex)
;; ================================================================================================
(format t "=== 5. Lock diversification (:none vs :weak-cas vs :strong-futex) ===~%")
(let ((tbl (concplan-make-rt-table :desktop-kevent)))
  (cc-assert (= (cc-rt-pick-lock tbl 500 4 1) +cc-lock-none+) "fiber-only must pick :none")
  (cc-assert (= (cc-rt-pick-lock tbl 20 4 0) +cc-lock-weak-cas+) "2% cold contention must pick :weak-cas")
  (cc-assert (= (cc-rt-pick-lock tbl 900 16 0) +cc-lock-futex-strong+)
             "90% hot 16-waiter contention must pick :strong-futex")
  (format t "  lock diversification verified: fiber->none, cold->weak-cas, hot->strong-futex.~%"))

;; ================================================================================================
;; 6. Static AOT vs Dynamic vs Hybrid resolution partitioning
;; ================================================================================================
(format t "=== 6. Static vs Dynamic vs Hybrid regime partitioning ===~%")
(let* ((tasks (list (make-conc-task :id 1 :role :compute :work-ns 100000 :work-max-ns 100000 :switches 1)
                    (make-conc-task :id 2 :role :compute :work-ns 100000 :work-max-ns 100000 :switches 1)))
       ;; sync 1 stays inside :spin [100..300 ns] -> :static
       ;; sync 2 crosses :spin -> :futex [500..200000 ns] -> :dynamic
       ;; sync 3 is explicitly :bounded-p nil -> :dynamic
       (syncs (list (make-conc-sync :id 1 :wait-ns 100 :wait-max-ns 300 :wait-p99-ns 300 :label "static-spin")
                    (make-conc-sync :id 2 :wait-ns 500 :wait-max-ns 200000 :wait-p99-ns 200000 :label "cross-regime")
                    (make-conc-sync :id 3 :wait-ns 50000 :bounded-p nil :label "unbounded")))
       (plan (concplan-solve :desktop-kevent tasks syncs)))
  (cc-check-ok "hybrid-partition" :desktop-kevent tasks syncs plan)
  (cc-assert (eq (getf plan :resolution) :hybrid) "mixed static+dynamic plan must be :hybrid, got ~S" (getf plan :resolution))
  (flet ((sres (id) (getf (find id (getf plan :syncs) :key (lambda (x) (getf x :id))) :resolution)))
    (cc-assert (eq (sres 1) :static) "sync 1 [100..300ns] must resolve :static")
    (cc-assert (eq (sres 2) :dynamic) "sync 2 [500..200000ns] crossing regime must resolve :dynamic")
    (cc-assert (eq (sres 3) :dynamic) "unbounded sync 3 must resolve :dynamic"))
  (format t "  static/dynamic/hybrid partitioning verified.~%"))

;; ================================================================================================
;; 7. Formal verifier catches 7 classes of broken plans
;; ================================================================================================
(format t "=== 7. CONCPLAN-VERIFY rejects 7 broken plan classes ===~%")
(let* ((tasks (list (make-conc-task :id 1 :work-ns 100000 :switches 1)
                    (make-conc-task :id 2 :work-ns 100000 :switches 1)))
       (syncs (list (make-conc-sync :id 1 :wait-ns 50000 :wait-p99-ns 50000 :ready-fibers 0 :waiters 1 :fd-mux-p nil)))
       (good (concplan-solve :desktop-kevent tasks syncs)))
  (flet ((must-fail (tag host plan &key det s)
           (let ((r (concplan-verify host tasks (or s syncs) plan :deterministic-p det)))
             (cc-assert (eq (car r) :fail) "verifier missed broken plan (~A): got ~S" tag r))))
    ;; 1. Deterministic mode given :thread
    (must-fail "det-thread" :desktop-kevent good :det t)
    ;; 2. Single-core / threadless host given :thread
    (must-fail "dos-thread" :dos-1c good)
    ;; 3. Hybrid workers exceeding host core count
    (let ((bad (copy-list good)))
      (setf (getf bad :execution) :hybrid (getf bad :workers) 99 (getf bad :fibers-per-worker) 1)
      (must-fail "oversub-workers" :desktop-kevent bad))
    ;; 4. Illegal :fiber-yield when ready-fibers = 0
    (let ((bad (copy-list good)))
      (setf (getf bad :syncs) (list (list :id 1 :mechanism :fiber-yield :resolution :static)))
      (must-fail "yield-no-fibers" :desktop-kevent bad))
    ;; 5. Illegal :timed-wait on host with mwait-turn-ns = 0
    (let ((bad (copy-list good)))
      (setf (getf bad :syncs) (list (list :id 1 :mechanism :timed-wait :resolution :static)))
      (must-fail "timed-wait-no-hw" :desktop-kevent bad))
    ;; 6. Illegal :mux-wait on 1 non-fd waiter
    (let ((bad (copy-list good)))
      (setf (getf bad :syncs) (list (list :id 1 :mechanism :mux-wait :resolution :static)))
      (must-fail "mux-single-nonfd" :desktop-kevent bad))
    ;; 7. Bogus :static claim on unbounded syncpoint
    (let ((bad (copy-list good))
          (usyncs (list (make-conc-sync :id 1 :wait-ns 50000 :bounded-p nil))))
      (setf (getf bad :syncs) (list (list :id 1 :mechanism :futex :resolution :static)))
      (must-fail "unbounded-static" :desktop-kevent bad :s usyncs)))
  (format t "  all 7 broken-plan classes rejected cleanly.~%"))

;; ================================================================================================
;; 8. Build-time hostisa_kit.h C constant emission (HOSTISA-EMIT-CONC-KIT)
;; ================================================================================================
(format t "=== 8. HOSTISA-EMIT-CONC-KIT build-time C header emission ===~%")
(let ((*cpu-clusters* '((0 :kind core :cpus (0 1 2 3 4 5) :cores 6 :smt 1 :clock-mhz 4800 :l3-kib 32768 :capacity 1024)))
      (*cpu-affinity* t))
  (let ((tbl (isel::hostisa-emit-conc-kit 'isel::unix 'isel::wait-io_uring 'isel::x86-64)))
    (cc-assert (= (ccrt-total-cores tbl) 6) "kit cores must be 6")
    (cc-assert (= (ccrt-affinity tbl) 1) "kit affinity must be 1")
    (cc-assert (= (ccrt-handoff-ns tbl) 2714) "kit handoff must come from unix.lisp (2714 ns)")))

(format t "ALL core_concplan TESTS PASSED.~%")
