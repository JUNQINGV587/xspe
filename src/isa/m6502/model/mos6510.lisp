;;;; mos6510.lisp - the MOS 6510 (the Commodore 64's): the NMOS 6502 core with an 6-bit I/O port at $0000/$0001.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MOS6510]: the port P0-P5 (:port-mask #x3F). Address $0000 is its data
;;;; direction register (1: an output), $0001 its data register; a read of
;;;; $0001 gives the output latch on the output pins and the machine's input
;;;; (m6502-pin) on the input pins. What the C64 wires to the pins (the memory
;;;; banking of P0-P2, the cassette on P3-P5) is the machine's.

(in-package :isa.m6502)

(defm6502 mos6510
  :doc "MOS 6510: the NMOS 6502 core with the 6-bit I/O port at $00/$01"
  :features (:nmos :undoc :decimal :port)
  :insn-bits 24 :rwidth 8 :port-mask #x3F)
