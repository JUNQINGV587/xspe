;;;; package.lisp - the ISA.VAX package: the DEC VAX on one description; its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.vax
  (:use :cl :core)
  (:export
    ;; CPU models (model.lisp, model/*.lisp)
    #:vax-models #:vax-model-isa #:with-vax-model
    #:vax780 #:uvax2 #:vax8600 #:nvax
    ;; the state (state.lisp): one struct for every model
    #:vax #:make-vax #:vax-p #:copy-vax
    #:vax-r #:vax-psl #:vax-pc #:vax-npc #:vax-ksp #:vax-esp #:vax-ssp #:vax-usp #:vax-isp
    #:vax-p0br #:vax-p0lr #:vax-p1br #:vax-p1lr #:vax-sbr #:vax-slr #:vax-pcbb #:vax-scbb
    #:vax-astlvl #:vax-sisr #:vax-mapen #:vax-iccs #:vax-todr #:vax-exc #:vax-eparam #:vax-eva
    #:vax-stop #:vax-irq #:vax-ivec #:vax-refused #:vax-unpred
    ;; the encodings (defvax.lisp, gen/opcodes.lisp)
    #:defvaxenc #:defvax #:vax-encoding #:vax-encodings
    ;; the guest role (exec.lisp, exc.lisp, asm.lisp), per model: vax780-step, nvax-run ...
    #:vax-reset #:vax-assemble
    ;; the host role (enc.lisp, cost.lisp)
    #:vax-insn-cost #:vax-insn-cost-units))
