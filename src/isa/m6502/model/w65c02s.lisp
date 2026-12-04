;;;; w65c02s.lisp - the WDC W65C02S: the 65C02 with the bit operations, WAI and STP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [W65C02S]: the CMOS core (the NMOS quirks fixed, decimal flags valid at
;;;; one cycle more, every opcode defined), Rockwell's RMB/SMB/BBR/BBS, and
;;;; WAI and STP. Bus cycles checked against [SST65X02] (set wdc65c02).
;;;; :dec-imm-adc and :dec-imm-sbc: the address the decimal cycle of an
;;;; immediate ADC and SBC reads (alu.lisp DECIMAL-CYCLE), [SST65X02]'s.

(in-package :isa.m6502)

(defm6502 w65c02s
  :doc "WDC W65C02S: the CMOS 65C02 with RMB/SMB/BBR/BBS, WAI and STP"
  :features (:cmos :decimal :bitops :wai-stp)
  :insn-bits 24 :rwidth 8 :dec-imm-adc #x7F :dec-imm-sbc #x00)
