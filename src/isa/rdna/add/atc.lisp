;;;; atc.lisp - RDNA 2's two ATC probes, added to a model's opcode table (the model's :opcodes-add).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; S_ATC_PROBE and S_ATC_PROBE_BUFFER are in [RDNA2ISA]'s SMEM table (Table 69, opcodes 38 and 39) and LLVM's
;;;; gfx1030 disassembles both there ([LLVMMC-AMDGPU]; the test rdna_llvm_gfx1030), but AMD's machine-readable
;;;; specification of RDNA 2 [AMDMRISA] (release 2026-02-20) lists neither, while its RDNA 1 has both at these
;;;; opcodes. Two lines from the guide's table, not generated.

(in-package :isa.rdna)

(defrdnaenc s_atc_probe smem 38)
(defrdnaenc s_atc_probe_buffer smem 39)
