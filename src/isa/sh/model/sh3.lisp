;;;; sh3.lisp - the SuperH model sh3: the SH-3 (SH7708/SH7709 class) without DSP or FPU, big-endian here.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH3SM]: banked R0-R7, SSR and SPC, the EXPEVT/INTEVT exception
;;;; model, the CPU core's control registers at #xFFFFFFD0-#xFFFFFFFF
;;;; [MAME] sh4.cpp sh3_base_device::ccn_map. The SH-3 chooses its byte
;;;; order by a pin; this model is big-endian (an SH-3 machine such as
;;;; MAME's cv1000 runs so). Its MMU (128 entries, 4-way) is not described
;;;; yet: MMUCR.AT = 1 is refused (mmu.lisp).

(in-package :isa.sh)

(defmodel sh3 :family sh
  :doc "the SH-3 (SH7708/SH7709 class): banked registers, MMU, no FPU"
  :level 3
  :endian :big
  :addr-mask #xFFFFFFFF
  :sr-mask #x700003F3
  :fpu nil
  :mmu :sh3
  :ccn :sh3
  :features ())
(defisa sh3 :width 16 :endian :big :state sh :doc "SuperH, the model sh3")
