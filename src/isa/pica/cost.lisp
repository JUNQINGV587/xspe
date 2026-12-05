;;;; cost.lisp - what the PICA200's work costs, in its GPU clocks: the build model's figures, with the gaps named.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (Fractions as decimals: the reader has no ratios.) The unit is one GPU
;;;; clock. A row: (class (:x latency cost nil nil source)), COST the clocks
;;;; per item. No figure here is measured, and no specification of the
;;;; PICA200 gives them: each is an OPEN GAP (refs.md [PICAGAPS]), from
;;;; memory and *(unverified)*:
;;;;
;;;;   :pixel      a triangle pixel through the fragment pipeline: 1 (one pixel a clock, at 268 MHz)
;;;;   :vertex     a vertex through the shader units: 1/4 of its program's instructions (four
;;;;               vertex units run a program each, one instruction a clock); priced as
;;;;               :shader-insn per instruction, divided by :vertex-units
;;;;   :shader-insn one shader instruction on one unit: 1
;;;;   :setup      a triangle's setup: 4
;;;;   :state      a register write of a command list: 1 (the command processor reads a word a clock)
;;;;   :texel      a texel read by the CPU's upload into VRAM: 1
;;;;
;;;; isel/pica.lisp prices its tiles with PICA-INSN-COST-UNITS: every shader
;;;; instruction 1 clock (no instruction is known to take longer *(unverified)*).

(in-package :isa.pica)

(defcostmodel pica200 :isa :pica :role :gpu :unit :clock
  :doc "DMP PICA200 of the 3DS at 268 MHz: GPU clocks per pixel, vertex, shader instruction, register write (all unverified)"
  :props (:clock-mhz 268 :pixels-per-clock 1 :vertex-units 4)
  :rows ((:pixel (:x nil 1 nil nil :unverified)) (:shader-insn (:x nil 1 nil nil :unverified))
         (:setup (:x nil 4 nil nil :unverified)) (:state (:x nil 1 nil nil :unverified))
         (:texel (:x nil 1 nil nil :unverified))))

(defun pica-cost-model () 'pica200)

(defun pica-insn-cost-units (op)
  "the cost of one shader instruction OP on one unit, in core's cost units (COST-UNITS): the same for every OP"
  (declare (ignore op))
  (cost-units (cost-class-entry 'pica200 :shader-insn)))
