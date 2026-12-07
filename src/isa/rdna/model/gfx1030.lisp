;;;; gfx1030.lisp - the RDNA model gfx1030: RDNA 2 (gfx10.3), as AMD's RDNA 2 guide describes it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [RDNA2ISA] "Feature Changes in RDNA2 Devices" and "Instruction
;;;; Changes" (pages 2-3): against RDNA 1, ray tracing (the BVH image
;;;; instructions), the dot products (V_DOT2/4/8...), image loads of MSAA
;;;; surfaces, global loads with "Add-TID", the clamped-subtract atomics of
;;;; buffer and global memory, the FMA forms of the legacy multiply-adds
;;;; (V_FMAC_LEGACY_F32, V_FMA_LEGACY_F32), VGPR and LDS allocation units
;;;; doubled; V_MAC_LEGACY_F32, V_MAD_LEGACY_F32, V_MAC_F32, V_MADMK_F32 and
;;;; V_MADAK_F32 removed. The encoding families are the same as every gfx10
;;;; model's (gen/fmt-<table>.lisp); :opcodes names the opcode table the generator
;;;; writes for the model (README.md, "Generating the families and the
;;;; opcode table"), :opcodes-add the two ATC probes AMD's specification
;;;; leaves out of RDNA 2 (add/atc.lisp).

(in-package :isa.rdna)

(defmodel gfx1030 :family rdna :isa rdna
  :doc "RDNA 2 (gfx10.3): AMD's RDNA 2 guide"
  :features (:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy)
  :opcodes :rdna2
  :opcodes-add (:atc)
  :vgpr-granule-wave64 8)
