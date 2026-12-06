;;;; bus.lisp - a machine's memory map under the PowerPC's loads, stores and fetches (XSPE_PPC_BUS).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after util.lisp (before any instruction body expands) when the
;;;; build's machine sets XSPE_PPC_BUS (files.cmake), as the MIPS models' bus
;;;; and AArch32's are (src/isa/mips/bus.lisp, src/isa/a32/bus.lisp): a
;;;; machine with devices in the address space and an address translation
;;;; of its own (the GameCube's registers at 0C000000h behind its BATs,
;;;; src/sys/gc/bus.lisp) routes every access of the CPU through functions
;;;; it defines again, instead of the flat guest memory of src/core/mem.lisp.
;;;; The memory (util.lisp's DEF-PPU-MEMORY) is declared again here with the
;;;; bus, so core's MEM and SET-MEM in the instructions become
;;;;
;;;;   (ppc-bus-read8 ea) .. (ppc-bus-read64 ea)       -> the value, in the model's byte order
;;;;   (ppc-bus-write8 ea v) .. (ppc-bus-write64 ea v)
;;;;
;;;; with EA the effective address (the machine translates it), and the step's
;;;; fetch (exec.lisp's PPU-FETCH, which reads *PPC-BUS*) becomes
;;;;
;;;;   (ppc-bus-fetch32 ea)                             -> the instruction word
;;;;
;;;; which is the 32-bit read until the machine defines it again (the 750
;;;; translates a fetch through its IBATs and data through its DBATs). The
;;;; definitions below are the flat memory (what a build without the bus has,
;;;; so the ISA's tests print the same with it), declared notinline: the
;;;; machine's own, loaded later, are the ones ECL calls and ctil lowers
;;;; (docs/lisp.md, "Packages"). A build without XSPE_PPC_BUS does not load
;;;; this file: the semantics read the core memory directly, which is what
;;;; isel's tiles match. A 32-bit model's (gekko's) addresses are 32 bits; no
;;;; 64-bit model has a bus yet.

(in-package :isa.ppc)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *ppc-bus* t))

(declaim (notinline ppc-bus-fetch32 ppc-bus-read8 ppc-bus-read16 ppc-bus-read32 ppc-bus-read64
                    ppc-bus-write8 ppc-bus-write16 ppc-bus-write32 ppc-bus-write64))

;; the flat memory in the model's byte order
(defun ppc-bus-read8 (a) (declare (type u32 a)) (mem-read 8 a))
(defun ppc-bus-read16 (a) (declare (type u32 a)) (with-isa (ppu) (mem-read 16 a (mem-order))))
(defun ppc-bus-read32 (a) (declare (type u32 a)) (with-isa (ppu) (mem-read 32 a (mem-order))))
(defun ppc-bus-read64 (a) (declare (type u32 a)) (with-isa (ppu) (mem-read 64 a (mem-order))))

;; an instruction fetch: the 32-bit read, for a machine that does not tell them apart
(defun ppc-bus-fetch32 (a) (declare (type u32 a)) (ppc-bus-read32 a))

(defun ppc-bus-write8 (a v) (declare (type u32 a) (type u8 v)) (mem-write 8 a v) nil)
(defun ppc-bus-write16 (a v) (declare (type u32 a) (type u16 v)) (with-isa (ppu) (mem-write 16 a v (mem-order))) nil)
(defun ppc-bus-write32 (a v) (declare (type u32 a) (type u32 v)) (with-isa (ppu) (mem-write 32 a v (mem-order))) nil)
(defun ppc-bus-write64 (a v) (declare (type u32 a) (type u64 v)) (with-isa (ppu) (mem-write 64 a v (mem-order))) nil)

;; the memory again, through the bus: (mem 32 a) is (ppc-bus-read32 (wrap 32 a))
(defmacro def-ppu-bus-memory ()
  `(defmem ppu :order (model-value :endian) :addr-width ,(ppu-xlen) :bus ppc-bus))
(def-ppu-bus-memory)
