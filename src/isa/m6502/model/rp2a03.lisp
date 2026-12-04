;;;; rp2a03.lisp - the Ricoh 2A03 (the NTSC NES's and Famicom's CPU): the NMOS 6502 core without decimal mode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "CPU": the core is the NMOS 6502's, its undocumented opcodes
;;;; included, but the decimal mode is cut off: D is a flag that PHP and PLP
;;;; keep, and ADC and SBC are binary whatever it holds. The APU and the
;;;; sprite DMA on the same die are the machine's.

(in-package :isa.m6502)

(defm6502 rp2a03
  :doc "Ricoh 2A03: the NMOS 6502 core with no decimal mode (NTSC NES)"
  :features (:nmos :undoc)
  :insn-bits 24 :rwidth 8)
