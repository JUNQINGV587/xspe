;;;; rsp.lisp - the MIPS model of the N64's Reality Signal Processor: the RCP's scalar core and its vector unit.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A cut-down MIPS R4000 integer core, 32-bit registers, big-endian, with a
;;;; 128-bit SIMD vector unit as coprocessor 2 [AETHER64] (include/aether64/
;;;; rsp.h, src/rsp/rsp_core.c's header) [N64BREW] "Reality Signal
;;;; Processor". What it has and lacks:
;;;;   - no HI/LO, multiply, divide, 64-bit, branch-likely, LL/SC, trap,
;;;;     LWL/LWR/SWL/SWR or COP1 instruction: their words do nothing;
;;;;   - no exceptions: ADD, ADDI and SUB never trap, loads and stores may be
;;;;     misaligned and wrap at the 4 KiB of DMEM;
;;;;   - a 12-bit pc into its 4 KiB IMEM: branch and jump targets wrap;
;;;;   - COP0 is the SP's and DP's registers; BREAK halts it.
;;;; Its encodings are rspenc.lisp's, its own semantics rsp.lisp's (the
;;;; scalar unit) and rspvu.lisp's (COP2). Features:
;;;;   :rsp-vu   coprocessor 2 is the RSP's vector unit

(in-package :isa.mips)

(defmodel rsp :family mips
  :doc "the N64 RCP's Reality Signal Processor: a 32-bit MIPS subset and a vector unit (COP2)"
  :level 1
  :xlen 32
  :endian :big
  :features (:rsp-vu))
(defisa rsp :width 32 :endian :big :state mips :doc "MIPS, the model rsp")
