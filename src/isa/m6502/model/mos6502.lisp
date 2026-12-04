;;;; mos6502.lisp - the NMOS 6502 (MOS Technology MCS6502): the family's first, with its undocumented opcodes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MCS6500] (the instruction set and its cycles), [64DOC] (each cycle on the
;;;; bus), [NMOS-NMS] (the opcodes the manual does not list). Every model of
;;;; the NMOS core below shares this behaviour; they differ in their pins.

(in-package :isa.m6502)

(defm6502 mos6502
  :doc "MOS 6502: the NMOS core, 16 address lines, decimal mode"
  :features (:nmos :undoc :decimal)
  :insn-bits 24 :rwidth 8)
