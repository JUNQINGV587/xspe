;;;; params.lisp - the PSP's memory map and clock.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Addresses as the CPU's bus sees them once the kernel (bit 31) and uncached
;;;; (bit 30) bits are dropped (bus.lisp) [PPSSPP] Core/MemMap.h: the
;;;; scratchpad, VRAM (2 MiB), RAM (32 MiB, the kernel's below 0880_0000h, the
;;;; user's from there). A user PRX is placed where the console's module
;;;; manager puts the first one, 0880_4000h [PPSSPP]; the HLE's import stubs
;;;; ("jr ra" and the syscall of their import, two words each) sit in the
;;;; kernel's RAM, where no user program reaches.

(in-package :sys.psp)

(defconstant +scratch-base+ #x00010000)
(defconstant +scratch-end+ #x00014000)
(defconstant +vram-base+ #x04000000)
(defconstant +vram-end+ #x04200000)
(defconstant +ram-base+ #x08000000)
(defconstant +ram-end+ #x0A000000)
(defconstant +user-base+ #x08800000)
(defconstant +prx-base+ #x08804000)
(defconstant +stub-base+ #x08000000)
;; the CPU's clock at its default setting [PPSSPP]
(defconstant +cpu-hz+ 222000000)
;; a vblank every 1/59.94 s [PPSSPP]: 16683 microseconds
(defconstant +vblank-usec+ 16683)
