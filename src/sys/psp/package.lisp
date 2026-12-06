;;;; package.lisp - the SYS.PSP package: the PlayStation Portable machine.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PSP (src/sys/psp/README.md): its memory map (params.lisp), the bus the
;;;; Allegrex reaches it through (bus.lisp), the CPU's run loop and threads
;;;; (cpu.lisp), the loader of ELF and PRX programs (loader.lisp). The HLE
;;;; (hle/, an area of its own) is in this package too.

(defpackage :sys.psp
  (:use :cl :core :lib :isa.mips)
  (:export
    ;; the memory map (params.lisp)
    #:+scratch-base+ #:+scratch-end+ #:+vram-base+ #:+vram-end+ #:+ram-base+ #:+ram-end+ #:+user-base+
    #:+prx-base+ #:+stub-base+ #:+cpu-hz+
    ;; the CPU and its threads (cpu.lisp)
    #:*cpu* #:*cpu-insns* #:*cpu-stopped* #:*cpu-faulted* #:*bus-fault-addr* #:cpu-run #:+cpu-go+ #:+cpu-stop+
    #:*vblanks*
    ;; the loader (loader.lisp)
    #:psp-load #:*imp-count* #:*imp-known* #:*imp-unknown*
    ;; the HLE's hooks (hle/)
    #:hle-call #:hle-tick #:hle-say-summary #:hle-start))
