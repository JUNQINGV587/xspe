;;;; bvh.lisp - RDNA 2's ray-tracing BVH instructions, added to a model's opcode table (the model's :opcodes-add).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gfx1013 (the PS5's, after [ANYPS5]) has RDNA 1's opcode table (gen/rdna1.lisp) with RDNA 2's two BVH
;;;; intersection instructions in MIMG, at RDNA 2's opcodes ([RDNA2ISA] Table 101, MIMG opcodes 230 and 231).
;;;; LLVM 19.1.7's gfx1013 disassembles both at these opcodes, and gfx1010 does not ([LLVMMC-AMDGPU]; the test
;;;; rdna_llvm_gfx1013). Two lines are copied from RDNA 2's table, not generated: no guide describes gfx1013.

(in-package :isa.rdna)

(defrdnaenc image_bvh_intersect_ray mimg 230)
(defrdnaenc image_bvh64_intersect_ray mimg 231)
