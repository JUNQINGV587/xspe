;;;; bus.lisp - the GBSM83's interface to its machine: one byte on the bus, an internal cycle, the interrupt lines, STOP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GBSM83 makes one access to its bus in each machine cycle (M-cycle, 4
;;;; T-cycles) [PANDOCS] "CPU Instruction Set", or an internal cycle with no
;;;; access. A machine steps its devices in each, so the description calls
;;;; it once per M-cycle, in the order the hardware makes them (SingleStepTests
;;;; [SSTGBSM83] check the order, tests/isa/gbsm83):
;;;;
;;;;   (gbsm83-bus-read8 a)     a read of the byte at A           (state.lisp's DEFMEM :bus: (mem 8 a))
;;;;   (gbsm83-bus-write8 a v)  a write of V at A                 ((set-mem 8 a v))
;;;;   (gbsm83-bus-idle)        an internal M-cycle (16-bit arithmetic, a taken branch, before a push ...)
;;;;   (gbsm83-irq-pending)     the requests both enabled and raised, IE and IF's low 5 bits; no bus cycle
;;;;   (gbsm83-irq-ack n)       the CPU takes request N (0 VBlank ... 4 Joypad): the machine clears IF's bit N
;;;;   (gbsm83-stop cpu)        STOP ran: the machine decides what follows (low power until a button, or
;;;;                          the Game Boy Color's speed switch when KEY1 asks for it)
;;;;
;;;; The definitions here are a machine with nothing but the core's flat
;;;; memory, for the ISA's tests (IE at #xFFFF and IF at #xFF0F read from it,
;;;; STOP halting); a machine defines them again, which is why they are
;;;; declared notinline (docs/lisp.md). The Game Boy Color's double speed is
;;;; the machine's alone: its devices take 2 T-cycles of their clock in an
;;;; M-cycle instead of 4; the CPU's cycles do not change.

(in-package :isa.gbsm83)

(declaim (notinline gbsm83-bus-read8 gbsm83-bus-write8 gbsm83-bus-idle gbsm83-irq-pending gbsm83-irq-ack gbsm83-stop))

(defun gbsm83-bus-read8 (a)
  (declare (type u32 a))
  (mem-read 8 (logand a #xFFFF)))

(defun gbsm83-bus-write8 (a v)
  (declare (type u32 a) (type (unsigned-byte 8) v))
  (mem-write 8 (logand a #xFFFF) v)
  nil)

(defun gbsm83-bus-idle () nil)

(defun gbsm83-irq-pending ()
  (logand (mem-read 8 #xFFFF) (mem-read 8 #xFF0F) #x1F))

(defun gbsm83-irq-ack (n)
  (declare (type (unsigned-byte 3) n))
  (mem-write 8 #xFF0F (logand (mem-read 8 #xFF0F) (lognot (ash 1 n)) #xFF))
  nil)

(defun gbsm83-stop (cpu)
  (declare (type gbsm83 cpu))
  (setf (gbsm83-halt cpu) 1)
  nil)
