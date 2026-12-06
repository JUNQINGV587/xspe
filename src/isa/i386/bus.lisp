;;;; bus.lisp - a machine's memory map under IA-32's loads, stores and fetches (XSPE_I386_BUS).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after state.lisp (before any DEFX86 body expands) when the
;;;; build's machine sets XSPE_I386_BUS (files.cmake), as AArch32's bus is
;;;; (src/isa/a32/bus.lisp): a machine with devices in the address space
;;;; (the Xbox's NV2A registers at FD000000h, src/sys/xbox/bus.lisp) routes
;;;; every access of the CPU through functions it defines again, instead of
;;;; the flat guest memory of src/core/mem.lisp. The memory (DEFMEM I386,
;;;; state.lisp) is declared again here with the bus, so core's MEM and
;;;; SET-MEM in the instructions (x86-load, x86-store), the x87's images
;;;; (x87.lisp) and the step's fetch (guest.lisp) become
;;;;
;;;;   (i386-bus-read8 a) .. (i386-bus-read128 a)       -> the value, little-endian
;;;;   (i386-bus-write8 a v) .. (i386-bus-write128 a v)
;;;;
;;;; whose definitions below are the flat memory (what a build without the
;;;; bus has). They are declared notinline: the machine's own definitions,
;;;; loaded later, are the ones ECL calls and ctil lowers (docs/lisp.md,
;;;; "Packages"). The 128-bit ones (SSE's m128, FXSAVE's images) are two
;;;; 64-bit accesses, low first: a machine defines those of 8 to 64 bits
;;;; only, if it likes. A build without XSPE_I386_BUS does not load this
;;;; file.

(in-package :isa.i386)

(declaim (notinline i386-bus-read8 i386-bus-read16 i386-bus-read32 i386-bus-read64
                    i386-bus-write8 i386-bus-write16 i386-bus-write32 i386-bus-write64))

(defun i386-bus-read8 (a) (declare (type u32 a)) (mem-read 8 a :le))
(defun i386-bus-read16 (a) (declare (type u32 a)) (mem-read 16 a :le))
(defun i386-bus-read32 (a) (declare (type u32 a)) (mem-read 32 a :le))
(defun i386-bus-read64 (a) (declare (type u32 a)) (mem-read 64 a :le))
(defun i386-bus-write8 (a v) (declare (type u32 a) (type u8 v)) (mem-write 8 a v :le) nil)
(defun i386-bus-write16 (a v) (declare (type u32 a) (type u16 v)) (mem-write 16 a v :le) nil)
(defun i386-bus-write32 (a v) (declare (type u32 a) (type u32 v)) (mem-write 32 a v :le) nil)
(defun i386-bus-write64 (a v) (declare (type u32 a) (type u64 v)) (mem-write 64 a v :le) nil)

(defun i386-bus-read128 (a)
  (declare (type u32 a))
  (logior (i386-bus-read64 a) (ash (i386-bus-read64 (wrap 32 (+ a 8))) 64)))
(defun i386-bus-write128 (a v)
  (declare (type u32 a) (type (unsigned-byte 128) v))
  (i386-bus-write64 a (wrap 64 v))
  (i386-bus-write64 (wrap 32 (+ a 8)) (bit-field v 64 64))
  nil)

;; the memory again, through the bus: (mem 32 a) is (i386-bus-read32 (wrap 32 a))
(defmem i386 :order :le :addr-width 32 :bus i386-bus)
