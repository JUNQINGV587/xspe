;;;; gfx1013.lisp - the RDNA model gfx1013: RDNA 1's opcodes with RDNA 2's ray tracing (the PS5's, the default).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The model AnyPS5 [ANYPS5] decodes the PS5's shaders as
;;;; (tools/gfx1013_isa_forms.txt: "AMD RDNA 1 baseline, plus RDNA 2 BVH
;;;; A-encoding forms and LLVM gfx1013 supplemental opcodes";
;;;; tools/isa_profiles.py): RDNA 1's (gfx10.1) opcode table, so the
;;;; multiply-adds RDNA 2 removes (V_MAC_F32, V_MADMK_F32, V_MADAK_F32,
;;;; V_MAC_LEGACY_F32, V_MAD_LEGACY_F32: [RDNA2ISA] "Instruction Changes")
;;;; are there, and the BVH intersection instructions of RDNA 2
;;;; (IMAGE_BVH_INTERSECT_RAY, IMAGE_BVH64_INTERSECT_RAY). Which of RDNA 2's
;;;; other additions (the dot products, MSAA loads, Add-TID, the clamped
;;;; subtract) it has is not established and left out until a source says
;;;; so. The encoding families are every gfx10 model's (gen/fmt-<table>.lisp). The
;;;; opcode table is RDNA 1's from AMD's specification [AMDMRISA]
;;;; (gen/rdna1.lisp; it lists IMAGE_MSAA_LOAD in RDNA 1 too, which the
;;;; table then has, with no feature claimed for it), with the BVH
;;;; instructions added (:opcodes-add, add/bvh.lisp).

(in-package :isa.rdna)

(defmodel gfx1013 :family rdna :isa rdna
  :doc "gfx1013: RDNA 1 (gfx10.1) opcodes plus RDNA 2's BVH instructions; the PS5's GPU after AnyPS5"
  :features (:bvh :mac-legacy :madmk)
  :opcodes :rdna1
  :opcodes-add (:bvh)
  :vgpr-granule-wave64 4)
