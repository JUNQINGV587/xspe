;;;; allegrex.lisp - the MIPS model of the PSP's CPU (and of its Media Engine): Sony's Allegrex.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MIPS II with 32-bit registers, little-endian, no load delay slot, and
;;;; the Allegrex's own instructions (binutils' INSN_ALLEGREX [BINUTILS]:
;;;; MIN, MAX, CLO, CLZ, SEB, SEH, WSBH, WSBW, BITREV, EXT, INS, ROR, RORV,
;;;; MADD, MSUB and their unsigned forms, the interrupt controller's MFIC and
;;;; MTIC, the debug unit's); a single-precision IEEE FPU (coprocessor 1);
;;;; the VFPU (coprocessor 2) [PPSSPP] [PSPDEVBINUTILS]. allegrex.lisp holds
;;;; what is its own. Its features:
;;;;   :jr-align    JR and JALR drop their target's low two bits, where MIPS
;;;;                raises an address error at the fetch ([PSPAUTOTESTS]
;;;;                cpu/jump/unaligned; state.lisp JUMP-TARGET)

(in-package :isa.mips)

(defmodel allegrex :family mips
  :doc "Sony Allegrex: the PSP's CPU and its Media Engine, MIPS II with its own instructions"
  :level 2
  :xlen 32
  :endian :little
  :features (:jr-align))
(defisa allegrex :width 32 :endian :little :state mips :doc "MIPS, the model allegrex")
