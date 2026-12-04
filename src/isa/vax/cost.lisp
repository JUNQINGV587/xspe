;;;; cost.lisp - what each VAX instruction costs: core's generic CPU model, by what its semantics do.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A first step (docs/isa.md, "As a host", "No model of its own"): the
;;;; VAX models have no cost model of their own yet, so their instructions
;;;; are priced with core's GENERIC-CPU (src/core/cost/generic.lisp) through
;;;; the operations each DEFVAX body performs (COST-SEM-ENTRY): ADDL an
;;;; :alu, ASHL a :shift, MULL a :mul, DIVL a :div. An instruction gains a
;;;; price when it gains semantics. The price is the body's, not the
;;;; specifiers' (each operand's memory accesses are in spec.lisp's
;;;; functions, called from it). Gap: each model's own timings (the
;;;; VAX-11/780's microcode cycle counts, the NVAX pipeline) are not
;;;; described; a model of each from DEC's documents is the next step.
;;;;
;;;; Found: core's COST-SEM-KINDS walks a form's arguments but not a car
;;;; that is itself a list, so the first binding of a LET is not seen
;;;; (ADDL3's (+ ...) and MULL3's (* ...) are there): most VAX bodies price
;;;; as :alu today. The fix is core's, and changes other ISAs' prices; it
;;;; is left to the maintainer.

(in-package :isa.vax)

(defun vax-insn-cost (m insn &optional (model 'generic-cpu))
  "-> the cost entry of instruction INSN (an insn-info or its name) of model
   M (a keyword) under MODEL, a model of kinds, and the kind it is priced
   as; nil when INSN has no semantics in M"
  (let ((i (if (symbolp insn)
               (find insn (isa-insn-list (vax-model-isa m)) :key #'insn-name)
               insn)))
    (when (and i (insn-body i))
      (cost-sem-entry (insn-body i) model))))

(defun vax-insn-cost-units (m insn &optional (model 'generic-cpu))
  "INSN's price in model M as the matcher sums it (COST-UNITS); nil without semantics"
  (let ((e (vax-insn-cost m insn model)))
    (and e (cost-units e))))
