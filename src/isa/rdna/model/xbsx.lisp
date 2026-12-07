;;;; xbsx.lisp - the RDNA model xbsx: the GPU of the Xbox Series X and S, RDNA 2 (gfx10.3), as gfx1030.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Microsoft's Xbox Series X and Series S GPUs are AMD RDNA 2 [XBSXHC]
;;;; *(unverified)*. No public guide or LLVM target gives the consoles' own
;;;; gfx number or opcode table. The maintainer chose (2026-12-05): the
;;;; consoles' ISA is gfx1030's, RDNA 2's table and features as AMD's guide
;;;; gives them [RDNA2ISA]. A difference found later becomes a feature of
;;;; this model. The encoding families are every gfx10 model's (gen/fmt-<table>.lisp).

(in-package :isa.rdna)

(defmodel xbsx :family rdna :isa rdna
  :doc "Xbox Series X|S: RDNA 2 (gfx10.3), taken as gfx1030 (the maintainer's choice)"
  :features (:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy)
  :opcodes :rdna2
  :opcodes-add (:atc)
  :vgpr-granule-wave64 8)
