;;;; sh1.lisp - the SuperH model sh1: the SH-1 (SH7032 class), big-endian, 28-bit external bus.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH1SH2PM]: the SH-1 lacks the SH-2's BT/S, BF/S, BRAF, BSRF, DT,
;;;; DMULS.L, DMULU.L, MAC.L and MUL.L (gen/opcodes.lisp has the table).
;;;; MAME's SH7032 masks an address below #x40000000 as the SH7604 does
;;;; [MAME] sh7032.cpp. The properties are model.lisp's.

(in-package :isa.sh)

(defmodel sh1 :family sh
  :doc "the SH-1 (SH7032 class): the first SuperH core"
  :level 1
  :endian :big
  :addr-mask #xC7FFFFFF
  :sr-mask #x000003F3
  :fpu nil
  :mmu nil
  :ccn nil
  :features ())
(defisa sh1 :width 16 :endian :big :state sh :doc "SuperH, the model sh1")
