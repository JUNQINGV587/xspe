;;;; cost.lisp - the SGX543MP4+'s cost model (the PS Vita's GPU): its USSE instructions and its work as a GPU host.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A model of role :gpu (docs/cost.md), for a build whose GPU host is the
;;;; SGX (XSPE_GPU=sgx: src/isa/usse's instructions as tiles, src/isa/gxm's
;;;; commands as the planner's). Only that build loads it (files.cmake): the
;;;; Vita's own build keeps the SPIR-V model of its Vulkan GPU.
;;;;
;;;; The unit is one clock of one core. No source gives the SGX543's timings:
;;;; neither ScarletNX nor Vita3K model them, and Imagination's documents of
;;;; the SGX are not public. Every figure is *(unverified)*, from the vendor's
;;;; public statements as remembered, and an open gap ([SGXGAPS], docs/refs.md):
;;;;
;;;;   :clock-mhz   111 (the Vita's default GPU clock; homebrew sets it from 41 to 222)
;;;;   :cores       4 (the "MP4": four cores, each its own tiles)
;;;;   :alu-f32     a vector F32 instruction of four components, one invocation: half a clock
;;;;                (each core's 4 USSE2 pipelines, each two F32 lanes a clock)
;;;;   :alu-f16     a vector F16 instruction of four components: a quarter clock
;;;;   :alu-int     an integer or bitwise instruction of four components: half a clock
;;;;   :scalar      a scalar complex operation (VCOMP: reciprocal, root, log, exp), one component: a
;;;;                quarter clock
;;;;   :move        a move: a quarter clock
;;;;   :texture     a texture read: half a clock (two texture units a core)
;;;;   :pixel       a pixel written to the tile buffer, its blend: half a clock (two a clock a core)
;;;;   :vertex      a vertex's fetch and setup: one clock
;;;;   :draw        a draw's command (sceGxmDraw), the GPU's side: 100 clocks
;;;;   :state       a state change (one sceGxmSet call), the GPU's side: 4 clocks
;;;;   :upload      a 16-bit pixel the CPU writes to the GPU's memory (shared LPDDR2: no bus to
;;;;                cross), in GPU clocks: a quarter clock

(in-package :isa.usse)

(defcostmodel sgx543mp4 :isa :usse :role :gpu :unit :clock
  :doc "PowerVR SGX543MP4+ of the PS Vita: one core's clocks per invocation's instruction, pixel, vertex, command (all unverified)"
  :props (:clock-mhz 111 :cores 4)
  :rows ((:alu-f32 (:x nil 0.5 nil nil :unverified)) (:alu-f16 (:x nil 0.25 nil nil :unverified))
         (:alu-int (:x nil 0.5 nil nil :unverified)) (:scalar (:x nil 0.25 nil nil :unverified))
         (:move (:x nil 0.25 nil nil :unverified)) (:texture (:x nil 0.5 nil nil :unverified))
         (:pixel (:x nil 0.5 nil nil :unverified)) (:vertex (:x nil 1 nil nil :unverified))
         (:draw (:x nil 100 nil nil :unverified)) (:state (:x nil 4 nil nil :unverified))
         (:upload (:x nil 0.25 nil nil :unverified))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun usse-insn-cost-class (name)
    "the cost class of USSE instruction NAME (a symbol): by what its semantics computes"
    (let ((n (symbol-name name)))
      (cond ((search "VCOMP" n) :scalar)
            ((or (string= n "VMOV") (string= n "VMOVC") (string= n "LIMM") (search "VPCK" n)) :move)
            ((search "V16" n) :alu-f16)
            ((or (search "VBW" n) (search "I16" n) (search "I32" n) (search "SOP" n)) :alu-int)
            ((string= n "SMP") :texture)
            (t :alu-f32))))

  (defun usse-insn-cost (name)
    "USSE instruction NAME's price in core's cost units (COST-UNITS) under SGX543MP4"
    (cost-units (cost-class-entry 'sgx543mp4 (usse-insn-cost-class name)))))
