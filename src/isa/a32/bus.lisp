;;;; bus.lisp - a machine's memory map under AArch32's loads, stores and fetches (XSPE_A32_BUS).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after state.lisp (before any DEFA32 body expands) when the
;;;; build's machine sets XSPE_A32_BUS (src/isa/a32/files.cmake), as the
;;;; MIPS models' bus is (src/isa/mips/bus.lisp): a machine with devices in
;;;; the address space (the Nintendo DS's I/O at 04000000h, its memories'
;;;; mirrors and VRAM banks, src/sys/nds/bus.lisp) routes every access of
;;;; the CPU through functions it defines again, instead of the flat guest
;;;; memory of src/core/mem.lisp. The memory (DEFMEM ARM, state.lisp) is
;;;; declared again here with the bus, so core's MEM and SET-MEM in the
;;;; instructions and the step's fetch become
;;;;
;;;;   (arm-bus-read8 a) .. (arm-bus-read64 a)          -> the value, little-endian
;;;;   (arm-bus-write8 a v) .. (arm-bus-write64 a v)
;;;;
;;;; whose definitions below are the flat memory (what a build without the
;;;; bus has). They are declared notinline: the machine's own definitions,
;;;; loaded later, are the ones ECL calls and ctil lowers (docs/lisp.md,
;;;; "Packages"). A build without XSPE_A32_BUS does not load this file.

(in-package :isa.a32)

(declaim (notinline arm-bus-read8 arm-bus-read16 arm-bus-read32 arm-bus-read64
                    arm-bus-write8 arm-bus-write16 arm-bus-write32 arm-bus-write64))

(defun arm-bus-read8 (a) (declare (type u32 a)) (mem-read 8 a :le))
(defun arm-bus-read16 (a) (declare (type u32 a)) (mem-read 16 a :le))
(defun arm-bus-read32 (a) (declare (type u32 a)) (mem-read 32 a :le))
(defun arm-bus-read64 (a) (declare (type u32 a)) (mem-read 64 a :le))
(defun arm-bus-write8 (a v) (declare (type u32 a) (type u8 v)) (mem-write 8 a v :le) nil)
(defun arm-bus-write16 (a v) (declare (type u32 a) (type u16 v)) (mem-write 16 a v :le) nil)
(defun arm-bus-write32 (a v) (declare (type u32 a) (type u32 v)) (mem-write 32 a v :le) nil)
(defun arm-bus-write64 (a v) (declare (type u32 a) (type u64 v)) (mem-write 64 a v :le) nil)

;; the memory again, through the bus: (mem 32 a) is (arm-bus-read32 (wrap 32 a))
(defmem arm :order :le :addr-width 32 :bus arm-bus)
