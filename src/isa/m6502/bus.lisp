;;;; bus.lisp - a machine's bus under the 6502 family's cycles (XSPE_M6502_BUS): every read and write a call, in order.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after state.lisp when the build's machine sets XSPE_M6502_BUS
;;;; (src/isa/m6502/files.cmake), as src/isa/mips/bus.lisp is for MIPS: a
;;;; machine with devices in the address space (the C64's VIC-II, SID and
;;;; CIAs at $D000-$DFFF, its banking by the 6510's port, its colour RAM)
;;;; gets every bus cycle of the CPU as a call of the functions below, which
;;;; it defines again (they are declared notinline). The memory (defmem
;;;; m6502) is declared again here with the bus, before any DEFOP body
;;;; expands, so the cycles of cycle.lisp become
;;;;
;;;;   (m6502-bus-read8 a)      a read cycle at bus address A -> the byte
;;;;   (m6502-bus-write8 a v)   a write cycle
;;;;
;;;; one call per cycle, in the order the CPU makes them, the dummy cycles
;;;; included: the machine steps its devices one cycle in each (the C64's
;;;; VIC-II steals cycles by RDY in a read cycle, its CIAs count). Two more:
;;;;
;;;;   (m6502-bus-peek8 a)      the byte at A with no cycle and no effect:
;;;;                            the step reads the instruction word ahead
;;;;                            with it (exec.lisp)
;;;;   (m6502-bus-idle)         an internal cycle with no access (the
;;;;                            HuC6280's and 65C816's; the NMOS core has none)
;;;;
;;;; Their definitions below are the flat memory, what a build without a bus
;;;; has, so the ISA's tests print the same with it. The interrupt lines are
;;;; the state's (irq, nmi, rst): a machine sets them, in a bus call too (an
;;;; IRQ raised in a cycle is seen at the next cycle's poll, cycle.lisp TICK).
;;;;
;;;; A build without XSPE_M6502_BUS does not load this file: the cycles are
;;;; then accesses of the flat memory, which is what isel's tiles match.

(in-package :isa.m6502)

(declaim (notinline m6502-bus-read8 m6502-bus-write8 m6502-bus-peek8 m6502-bus-idle))

(defun m6502-bus-read8 (a) (declare (type (unsigned-byte 32) a)) (mem-read 8 a))
(defun m6502-bus-write8 (a v) (declare (type (unsigned-byte 32) a) (type (unsigned-byte 8) v)) (mem-write 8 a v) nil)
(defun m6502-bus-peek8 (a) (declare (type (unsigned-byte 32) a)) (mem-read 8 a))
(defun m6502-bus-idle () nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *m6502-bus* 'm6502-bus))
(defmem m6502 :order :le :addr-width 24 :bus m6502-bus)
