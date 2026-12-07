;;;; gfx1033.lisp - the RDNA model gfx1033: Van Gogh / Sephiroth (Steam Deck, RDNA 2, GC 10.3.1).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Van Gogh / Sephiroth (Steam Deck APU, PCI device ID 1002:1435,
;;;; AMDGPU_FAMILY_VGH = 144, GC IP 10.3.1 [LNXAMDGPU] [MESADEV]): an RDNA 2
;;;; (gfx10.3) GPU with the same instruction set as gfx1030 (RDNA 2's opcode
;;;; table and ATC probes) and 8 CUs (4 WGPs).

(in-package :isa.rdna)

(defmodel gfx1033 :family rdna :isa rdna
  :doc "RDNA 2 (gfx10.3.1, Van Gogh / Sephiroth: Steam Deck)"
  :features (:bvh :dot :image-msaa-load :global-addtid :atomic-csub :fma-legacy)
  :opcodes :rdna2
  :opcodes-add (:atc)
  :vgpr-granule-wave64 8)
