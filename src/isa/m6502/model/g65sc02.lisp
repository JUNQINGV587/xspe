;;;; g65sc02.lisp - the GTE G65SC02 (65SC02): the 65C02 without the bit operations, WAI and STP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 65SC02 has the 65C02's instruction set less RMB/SMB/BBR/BBS
;;;; [R65C02]'s and WDC's WAI/STP: the instruction set of the SY65C02
;;;; (sy65c02.lisp). Its NOPs' lengths and cycles and the address of its
;;;; decimal cycle of an immediate operand are taken as the Synertek's
;;;; *(unverified: no data of a G65SC02)*.

(in-package :isa.m6502)

(defm6502 g65sc02
  :doc "GTE G65SC02 (65SC02): the CMOS 65C02 without RMB/SMB/BBR/BBS, WAI, STP"
  :features (:cmos :decimal)
  :insn-bits 24 :rwidth 8 :dec-imm-adc #x56 :dec-imm-sbc #x00)
