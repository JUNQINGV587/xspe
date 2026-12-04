;;;; mos6507.lisp - the MOS 6507 (the Atari 2600's): the NMOS 6502 core with 13 address lines and no IRQ or NMI pin.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MOS6507]: a 28-pin 6502. A0-A12 leave the chip, so the bus sees each
;;;; address modulo 8 KiB (:a13); IRQ and NMI are not bonded out, so a machine
;;;; cannot assert them (the step never takes one; BRK still uses the IRQ
;;;; vector, at $1FFE in the bus's terms).

(in-package :isa.m6502)

(defm6502 mos6507
  :doc "MOS 6507: the NMOS 6502 core, 13 address lines, no IRQ or NMI pin"
  :features (:nmos :undoc :decimal :a13 :no-int)
  :insn-bits 24 :rwidth 8)
