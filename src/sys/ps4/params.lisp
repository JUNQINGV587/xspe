;;;; params.lisp - the PS4's build-time parameters of the Orbis family's shared area.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; src/sys/orbis is shared by the PS4 and the PS5; what differs between
;;;; them is a constant here (docs/design.md, "Zero cost"), never a run-time
;;;; test: the SELF header's magic and version, and where the loader and the
;;;; kernel put things in the guest's address space.
;;;;
;;;; The address space is the core's flat 4 GiB (src/core/mem.lisp): every
;;;; guest address the HLE hands out is below 2^32, so the x86-64 code's
;;;; 64-bit pointers have zero upper halves. The layout:
;;;;
;;;;   #x00010000  HLE thunks: an import bound to an HLE function points here
;;;;   #x00400000  modules: eboot.bin, then each PRX, page aligned
;;;;   #x60000000  lib's staging area (files read whole, src/lib/util.lisp)
;;;;   #x80000000  the kernel's memory: direct and flexible memory, mmap
;;;;   #xE0000000  thread stacks
;;;;   #xF0000000  thread control blocks and static TLS
;;;;   #xFFF00000  the kernel's own data (module names, HLE variables)
;;;;
;;;; Sources: the SELF header's layout and the PS4 ELF extensions as
;;;; shadPS4's src/core/loader/elf.h describes them [SHADPS4] (a reference
;;;; for facts, no code taken).

(in-package :sys.orbis)

;; the SELF headers this machine loads: their first words read big-endian (a
;; list, fixed at build time: the PS4 has one, 4F 15 3D 1D; self.lisp's
;; self-magic-p tests each), and the version byte that follows (PS4 SELFs: 0)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *self-magics* '(#x4F153D1D)))
(defconstant +self-version+ 0)

;; the address layout above
(defconstant +thunk-base+ #x00010000)
(defconstant +thunk-size+ #x00100000)
(defconstant +module-base+ #x00400000)
(defconstant +module-end+ #x60000000)
(defconstant +kmem-base+ #x80000000)
(defconstant +kmem-end+ #xE0000000)
(defconstant +stack-base+ #xE0000000)
(defconstant +stack-end+ #xF0000000)
(defconstant +tcb-base+ #xF0000000)
(defconstant +tcb-end+ #xFFF00000)
(defconstant +kdata-base+ #xFFF00000)
(defconstant +kdata-end+ #xFFFFF000)

;; the direct memory the kernel reports (sceKernelGetDirectMemorySize); the
;; console's 5 GiB do not fit the flat space, so the share of it the
;; kernel's range holds
(defconstant +direct-memory-size+ #x50000000)
