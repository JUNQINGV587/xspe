;;;; arm7tdmi.lisp - the AArch32 model of the ARM7TDMI: ARMv4T.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ARMv4T [ARMARM5] as the ARM7TDMI implements it [ARM7TDMITRM]: the A32
;;;; (ARM) and T16 (Thumb) instruction sets and nothing after them. None of
;;;; arch.lisp's architecture features: CLZ, BLX, BKPT, the DSP additions,
;;;; LDRD, STRD, PLD, the media instructions, the exclusives, the hints,
;;;; Thumb-2, the VFP and Advanced SIMD are UNDEFINED. No CP15: MRC and MCR
;;;; to p14 and p15 are UNDEFINED [ARM7TDMITRM]. Its features:
;;;;
;;;;   :privileged  every processor mode, the banked registers, the SPSRs,
;;;;                exception entry and return, the IRQ and FIQ lines
;;;;                (mode.lisp, priv.lisp); the vector base (ARM-VBASE)
;;;;                is the machine's: 0, or #xFFFF0000 where its HIVECS
;;;;                input is high
;;;;   :swp         SWP, SWPB
;;;;   :bl-halves   Thumb's BL as two 16-bit instructions (thumb-branch.lisp);
;;;;                no Thumb instruction is 32 bits long
;;;;
;;;; and ARMv4's behaviours (the models without :armv5t, :armv7): an
;;;; unaligned LDR rotates the aligned word, a load of the pc does not
;;;; interwork, LDM's write-back of a base it loads keeps the loaded value,
;;;; and a store of R15 gives the instruction's address + 12
;;;; (:pc-store-offset). The differences are tabled in
;;;; docs/a32-from-sail.md ("The models").

(in-package :isa.a32)

(defmodel arm7tdmi :family a32 :isa (a32 t32 t16)
  :doc "ARM7TDMI: ARMv4T, ARM and Thumb-1, every mode, no coprocessor"
  :features (:privileged :swp :bl-halves)
  :pc-store-offset 12)
