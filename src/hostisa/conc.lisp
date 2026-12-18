;;;; conc.lisp - wire hostisa platform, wait-mux, and host-CPU fiber switch tables into core:concplan.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Bridges src/hostisa/platform/*.lisp (helper-handoff, kernel-wait, mux-wait), src/hostisa/wait/*.lisp
;;;; (io_uring, epoll, kevent, poll, select, win32 mux-wait), src/hostisa/cpu.lisp (HOSTISA-SWITCH-PRICE),
;;;; and src/core/cputopo.lisp (*CPU-CLUSTERS*) into CORE:CONCPLAN-HOST-FROM-ENV with zero duplicated tables.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun hostisa-fiber-switch-ns (host-cpu &key (gpr-footprint 6) (vec-footprint 0))
    "Derive user-space fiber context-switch cost (ns) for HOST-CPU from src/hostisa/cpu.lisp."
    (let* ((cpu (cdr (assoc host-cpu *hostcpus*)))
           (mhz (or (and cpu (getf cpu :mhz)) 2400))
           (g (min gpr-footprint (or (and cpu (getf cpu :gpr)) 6)))
           (v (min vec-footprint (or (and cpu (getf cpu :vec)) 0)))
           (sr (max 1 (or (and cpu (getf cpu :save-regs)) 1)))
           (vsr (max 1 (or (and cpu (getf cpu :vsave-regs)) 1)))
           ;; Save + restore instructions (2x: save current fiber, restore target fiber) + cold line miss
           (ops (+ (* 2 (+ (ceiling g sr) (ceiling v vsr))) 2))
           (cycles (+ ops (or (and cpu (getf cpu :line-miss)) 12))))
      (max 1 (ceiling (* 1000 cycles) mhz))))

  (defun hostisa-register-conc-host (name platform-isa &key wait-isa (host-cpu 'x86-64)
                                           clusters (affinity nil aff-p)
                                           spin-turn-ns mwait-turn-ns mwait-busy-permille weak-cas-ns)
    "Register a core:concplan host profile NAME directly from hostisa PLATFORM-ISA, optional WAIT-ISA,
     HOST-CPU (src/hostisa/cpu.lisp), and CLUSTERS (defaulting to core:*cpu-clusters*)."
    (let ((plat-api (hostisa-api platform-isa))
          (wait-api (and wait-isa (hostisa-api wait-isa)))
          (fsw (hostisa-fiber-switch-ns host-cpu)))
      (if aff-p
          (concplan-host-from-env name
                                  :platform-api plat-api :wait-api wait-api
                                  :clusters clusters :affinity affinity
                                  :fiber-switch-ns fsw
                                  :spin-turn-ns spin-turn-ns
                                  :mwait-turn-ns mwait-turn-ns
                                  :mwait-busy-permille mwait-busy-permille
                                  :weak-cas-ns weak-cas-ns)
          (concplan-host-from-env name
                                  :platform-api plat-api :wait-api wait-api
                                  :clusters clusters
                                  :fiber-switch-ns fsw
                                  :spin-turn-ns spin-turn-ns
                                  :mwait-turn-ns mwait-turn-ns
                                  :mwait-busy-permille mwait-busy-permille
                                  :weak-cas-ns weak-cas-ns)))))
