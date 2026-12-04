;;;; r65c02.lisp - the Rockwell R65C02: the 65C02 with the bit operations, without WAI and STP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [R65C02]: the CMOS core with RMB/SMB/BBR/BBS; CB and DB are NOPs.
;;;; Bus cycles checked against [SST65X02] (set rockwell65c02), whose
;;;; decimal cycle of an immediate ADC reads $59 (:dec-imm-adc).

(in-package :isa.m6502)

(defm6502 r65c02
  :doc "Rockwell R65C02: the CMOS 65C02 with RMB/SMB/BBR/BBS"
  :features (:cmos :decimal :bitops)
  :insn-bits 24 :rwidth 8 :dec-imm-adc #x59 :dec-imm-sbc #x00)
