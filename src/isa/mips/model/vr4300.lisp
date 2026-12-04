;;;; vr4300.lisp - the MIPS model of the N64's CPU, the NEC VR4300 (an R4300i core).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MIPS III, 64-bit registers, big-endian [VR4300UM]; the behaviour is
;;;; [AETHER64]'s (include/aether64/r4300.h, src/cpu/*.c), translated. What
;;;; is the VR4300's own, and where it is described:
;;;;   :translate   the ISA translates addresses: kseg0/kseg1, the 32-entry
;;;;                joint TLB, its exceptions (mmu4k.lisp); its loads,
;;;;                stores and fetches give a machine's bus PHYSICAL
;;;;                addresses (state.lisp WITH-VADDR, exec.lisp)
;;;;   :fpu64       coprocessor 1 is MIPS III's FPU, IEEE single and double
;;;;                with words and longs, FR=0 and FR=1 (fpu4k.lisp)
;;;;   :caches      the 16 KiB instruction and 8 KiB data caches and CACHE
;;;;                (cache4k.lisp; an LLE build only, src/sys/n64/README.md)
;;;;   :rel-npc     a branch's target and a link are formed from the next
;;;;                instruction's address (npc), not from the branch's own
;;;;                address plus 4: they differ for a branch in another
;;;;                branch's delay slot, whose next instruction is the first
;;;;                branch's target ([AETHER64] src/cpu/interp.c,
;;;;                branch_target; state.lisp MIPS-REL-BASE)
;;;;   :slot-bd     every branch and jump makes the next instruction a delay
;;;;                slot (Cause.BD), taken or not; a likely branch not taken
;;;;                skips its slot and makes none ([AETHER64]
;;;;                src/cpu/cpu_internal.h, cpu_branch, cpu_branch_likely;
;;;;                exec.lisp)
;;;;   :pc64        the pc is 64 bits: the 32-bit pc slots with the x words
;;;;                pcx, npcx, nnpcx (state.lisp VR-PC64, JUMP-TARGET;
;;;;                exec.lisp). An HLE build's is 32 bits: a jump, a
;;;;                branch or an ERET to an address that is not a
;;;;                sign-extended 32-bit one, and a fall-through from
;;;;                7FFF_FFFCh, are refused (vrdefs.lisp VR4300-PC-TARGET)
;;;; Its coprocessor 0 is cop0r4k.lisp, its integer instructions that differ
;;;; from MIPS I/III's mips4k.lisp. It has no load delay slot (loads
;;;; interlock) and no coprocessor 2 (the moves reach one latch).

(in-package :isa.mips)

(defmodel vr4300 :family mips
  :doc "NEC VR4300, the N64's CPU: MIPS III, big-endian"
  :level 3
  :xlen 64
  :endian :big
  :features (:translate :fpu64 :caches :rel-npc :slot-bd :pc64))
(defisa vr4300 :width 32 :endian :big :state mips :doc "MIPS, the model vr4300")
