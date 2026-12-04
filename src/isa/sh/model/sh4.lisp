;;;; sh4.lisp - the SuperH model sh4: the SH-4 (SH7750/SH7091), the Dreamcast's CPU, little-endian.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH4SM], [MAME] sh4.cpp: the SH-3's programming model with SGR and
;;;; DBR, SR.FD, the FPU (single and double precision, two banks, FIPR,
;;;; FTRV, FSCA, FSRRA), the MMU of 64 UTLB and 4 ITLB entries, the store
;;;; queues, the CPU core's control registers at #xFF000000. The Dreamcast
;;;; runs it little-endian.

(in-package :isa.sh)

(defmodel sh4 :family sh
  :doc "the SH-4 (SH7750/SH7091): the Sega Dreamcast's CPU"
  :level 4
  :endian :little
  :addr-mask #xFFFFFFFF
  :sr-mask #x700083F3
  :fpu t
  :mmu :sh4
  :ccn :sh4
  :features (:fpu :sgr :sq))
(defisa sh4 :width 16 :endian :little :state sh :doc "SuperH, the model sh4")
