;;;; arm7tdmi.lisp - the AArch32 model of the ARM7TDMI (the Nintendo DS's ARM7): ARMv4T.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ARMv4T [ARMARM5] as the ARM7TDMI implements it [ARM7TDMITRM]: the A32
;;;; (ARM) and T16 (Thumb) instruction sets and nothing after them. None of
;;;; arch.lisp's architecture features: CLZ, BLX, BKPT, the DSP additions,
;;;; LDRD, STRD, PLD, the media instructions, the exclusives, the hints,
;;;; Thumb-2, the VFP and Advanced SIMD are UNDEFINED. No coprocessor but
;;;; the machine's (MRC and MCR reach the CP15 hook; the ARM7TDMI has no
;;;; CP15 [ARM7TDMITRM]). Thumb's BL is two 16-bit instructions
;;;; (:bl-halves, thumb-branch.lisp), and no Thumb instruction is 32 bits
;;;; long. It runs every processor mode (:privileged, mode.lisp). The differences are tabled in docs/a32-from-sail.md ("The models").

(in-package :isa.a32)

(defmodel arm7tdmi :family a32 :isa (a32 t32 t16)
  :doc "ARM7TDMI: ARMv4T, ARM and Thumb-1, no coprocessor"
  :features (:privileged :bl-halves))
