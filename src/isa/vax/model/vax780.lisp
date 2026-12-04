;;;; vax780.lisp - the VAX model vax780: the VAX-11/780, the first VAX, with the G and H floating microcode.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM] [VAXHB]: the whole instruction set in microcode, G_floating
;;;; and H_floating with the optional floating-point microcode (KU780)
;;;; *(unverified)*. Interval timer (ICCS NICR ICR) and console (RXCS RXDB
;;;; TXCS TXDB) registers. 30-bit physical addresses. SID: CPU type 1
;;;; *(unverified)*. The properties and features are model.lisp's.

(in-package :isa.vax)

(defmodel vax780 :family vax
  :doc "the VAX-11/780: the first VAX, the whole instruction set"
  :pa-bits 30
  :sid #x01000000
  :iprs (25 26 32 33 34 35)
  :cycle-factor 100
  :float-errors :fault
  :emulated ()
  :features (:f-float :d-float :g-float :h-float :octaword :movc :string :crc :decimal))
(defisa vax780 :width 16 :endian :little :state vax :doc "VAX, the model vax780")
