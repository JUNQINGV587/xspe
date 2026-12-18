;;;; bus.lisp - a machine's memory map under x86-64's loads, stores and fetches (XSPE_X86_BUS).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after state.lisp (before any DEFX86 body expands) when the
;;;; build's machine sets XSPE_X86_BUS (files.cmake), as IA-32's bus is
;;;; (src/isa/i386/bus.lisp): a machine whose 64-bit mode runs on its own
;;;; memory map (the Q35 PC's paging and devices, src/sys/q35/cpu.lisp)
;;;; routes every access of the guest's forms through functions it defines
;;;; again, instead of the flat guest memory of src/core/mem.lisp. The memory
;;;; (DEFMEM X86, state.lisp) is declared again here with the bus, so core's
;;;; MEM and SET-MEM in the forms and the decoder's fetch (guest.lisp) become
;;;;
;;;;   (x86-bus-read8 a) .. (x86-bus-read128 a)       -> the value, little-endian
;;;;   (x86-bus-write8 a v) .. (x86-bus-write128 a v)
;;;;
;;;; on linear addresses of 64 bits. The definitions below are the flat
;;;; memory's (what a build without the bus has); they are notinline, so a
;;;; machine's own, loaded later, are the ones called. The 128-bit accesses
;;;; are two 64-bit ones, low first.

(in-package :isa.x86)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *x86-bus-on* t))

(declaim (notinline x86-bus-read8 x86-bus-read16 x86-bus-read32 x86-bus-read64
                    x86-bus-write8 x86-bus-write16 x86-bus-write32 x86-bus-write64 x86-bus-fetch-ok))

;; the N bytes of the instruction at A may run -> 1; else 0, the fault (X86-FAULT) set by the machine: the flat
;; memory runs everything (a machine whose fetch faults in its reads, the Q35 PC's, has its fault from those)
(defun x86-bus-fetch-ok (a n) (declare (type u64 a n) (ignore a n)) 1)

(defun x86-bus-read8 (a) (declare (type u64 a)) (mem-read 8 a :le))
(defun x86-bus-read16 (a) (declare (type u64 a)) (mem-read 16 a :le))
(defun x86-bus-read32 (a) (declare (type u64 a)) (mem-read 32 a :le))
(defun x86-bus-read64 (a) (declare (type u64 a)) (mem-read 64 a :le))
(defun x86-bus-write8 (a v) (declare (type u64 a) (type u8 v)) (mem-write 8 a v :le) nil)
(defun x86-bus-write16 (a v) (declare (type u64 a) (type u16 v)) (mem-write 16 a v :le) nil)
(defun x86-bus-write32 (a v) (declare (type u64 a) (type u32 v)) (mem-write 32 a v :le) nil)
(defun x86-bus-write64 (a v) (declare (type u64 a) (type u64 v)) (mem-write 64 a v :le) nil)

(defun x86-bus-read128 (a)
  (declare (type u64 a))
  (logior (x86-bus-read64 a) (ash (x86-bus-read64 (wrap 64 (+ a 8))) 64)))
(defun x86-bus-write128 (a v)
  (declare (type u64 a) (type (unsigned-byte 128) v))
  (x86-bus-write64 a (wrap 64 v))
  (x86-bus-write64 (wrap 64 (+ a 8)) (bit-field v 64 64))
  nil)

;; the memory again, through the bus: (mem 32 a) is (x86-bus-read32 a)
(defmem x86 :order :le :addr-width 64 :bus x86-bus)
