;;;; params.lisp - the 3DS application's memory map in the core's flat 4 GiB, and its clock.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The ARM11 addresses 32 bits, so the application's virtual space is the
;;;; core's flat 4 GiB (src/core/mem.lisp) as it is. Where the 3DS's kernel
;;;; puts things, the machine does [SCARLETNX src/3ds/runtime/internal.h,
;;;; ctr_process.h, process.c] (unverified against the console):
;;;;
;;;;   #x00100000  the code: text, read-only data, data and BSS (ExHeader)
;;;;   #x08000000  the heap (ControlMemory's COMMIT), to #x10000000; the main
;;;;               thread's stack ends at #x10000000, below it
;;;;   #x10000000  the shared memory blocks the application maps, to #x14000000
;;;;   #x14000000  the linear heap of a kernel before 2.44, which maps FCRAM in
;;;;               order (physical #x20000000 + n is linear base + n)
;;;;   #x1F000000  VRAM, 6 MiB (physical #x18000000)
;;;;   #x1FF00000  DSP RAM, 512 KiB (physical #x1FF00000)
;;;;   #x1FF80000  the configuration page (read-only)
;;;;   #x1FF81000  the shared page (read-only)
;;;;   #x1FF82000  the threads' TLS, #x200 bytes each
;;;;   #x30000000  the linear heap of a kernel of 2.44 (system 8.0.0) or later
;;;;   #x60000000  lib's staging area (src/lib/util.lisp): files read at load
;;;;
;;;; The clock: the ARM11 runs at 268111856 Hz, the system tick's rate
;;;; (svcGetSystemTick) [SCARLETNX src/3ds/kernel/kernel.c]; the guest's time
;;;; is the instructions run, one tick each, as a model of an in-order core's
;;;; average (the Vita's machine does the same: src/sys/vita/params.lisp).
;;;; The display's frame is 1/60 s of that clock.

(in-package :sys.ctr)

(defconstant +page+ #x1000)
(defconstant +code-base+ #x00100000)
(defconstant +heap-base+ #x08000000)
(defconstant +heap-end+ #x10000000)
(defconstant +stack-top+ #x10000000)
(defconstant +shared-base+ #x10000000)
(defconstant +shared-end+ #x14000000)
(defconstant +linear-old+ #x14000000)
(defconstant +linear-new+ #x30000000)
(defconstant +vram-base+ #x1F000000)
(defconstant +vram-size+ #x00600000)
(defconstant +vram-phys+ #x18000000)
(defconstant +dspram-base+ #x1FF00000)
(defconstant +dspram-size+ #x00080000)
(defconstant +config-page+ #x1FF80000)
(defconstant +shared-page+ #x1FF81000)
(defconstant +tls-base+ #x1FF82000)
(defconstant +tls-slot+ #x200)
;; the APPLICATION resource limit's threads, the main thread included
(defconstant +max-threads+ 32)
;; FCRAM: 128 MiB on the Old 3DS, from physical #x20000000
(defconstant +fcram-phys+ #x20000000)
(defconstant +fcram-size+ #x08000000)

(defconstant +cpu-hz+ 268111856)
(defconstant +frame-ticks+ 4468531)          ; 268111856 / 60
