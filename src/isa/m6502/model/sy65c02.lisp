;;;; sy65c02.lisp - the Synertek SY65C02: the 65C02 without the bit operations, WAI and STP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The CMOS core alone [W65C02S] table 5-2 without its bit operations and
;;;; WAI/STP: their opcodes are NOPs (cmos.lisp). Bus cycles checked
;;;; against [SST65X02] (set synertek65c02), whose decimal cycle of an
;;;; immediate ADC reads $56 (:dec-imm-adc).

(in-package :isa.m6502)

(defm6502 sy65c02
  :doc "Synertek SY65C02: the CMOS 65C02 without RMB/SMB/BBR/BBS, WAI, STP"
  :features (:cmos :decimal)
  :insn-bits 24 :rwidth 8 :dec-imm-adc #x56 :dec-imm-sbc #x00)
