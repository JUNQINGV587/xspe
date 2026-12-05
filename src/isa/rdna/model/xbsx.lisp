;;;; xbsx.lisp - the RDNA model xbsx: the GPU of the Xbox Series X and S, RDNA 2 (gfx10.3).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Microsoft's Xbox Series X and Series S GPUs are AMD RDNA 2 [XBSXHC]
;;;; *(unverified)*: the same generation as gfx1030, with RDNA 2's ray tracing
;;;; (the BVH instructions). No public guide or LLVM target gives the
;;;; consoles' own gfx number or its opcode table, so this model takes RDNA
;;;; 2's table and features as AMD's guide gives them for gfx1030 [RDNA2ISA]
;;;; until a source says how the consoles differ (the maintainer's choice,
;;;; README.md "Models"). The encoding families are every gfx10 model's
;;;; (formats.lisp).

(in-package :isa.rdna)

(defmodel xbsx :family rdna :isa rdna
  :doc "Xbox Series X|S: RDNA 2 (gfx10.3), the RDNA 2 guide's opcodes and features (unverified)"
  :features (:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy)
  :opcodes :rdna2
  :vgpr-granule-wave64 8)
