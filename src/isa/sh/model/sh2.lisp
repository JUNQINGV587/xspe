;;;; sh2.lisp - the SuperH model sh2: the SH-2 (SH7604), the Sega Saturn's two CPUs, big-endian.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH1SH2PM], [MAME] sh7604.cpp: the SH7604's address mask #xC7FFFFFF
;;;; for the cache and cache-through areas below #x40000000. Its on-chip
;;;; modules (cache control, DMAC, divider, FRT, WDT, SCI, BSC, INTC at
;;;; #xFFFFFE00 and up) are the machine's: the description passes those
;;;; addresses to the bus (README.md, "The boundary").

(in-package :isa.sh)

(defmodel sh2 :family sh
  :doc "the SH-2 (SH7604): the Sega Saturn's master and slave CPUs"
  :level 2
  :endian :big
  :addr-mask #xC7FFFFFF
  :sr-mask #x000003F3
  :fpu nil
  :mmu nil
  :ccn nil
  :features ())
(defisa sh2 :width 16 :endian :big :state sh :doc "SuperH, the model sh2")
