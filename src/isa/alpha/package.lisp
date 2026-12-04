;;;; package.lisp - the ISA.ALPHA package: the DEC Alpha AXP family on one description; its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.alpha
  (:use :cl :core)
  (:export
    ;; CPU models (model.lisp, model/*.lisp)
    #:alpha-models #:alpha-model-isa #:with-alpha-model
    #:ev4 #:ev45 #:ev5 #:ev56 #:pca56 #:ev6 #:ev67 #:ev68
    ;; the state (state.lisp): one struct for every model
    #:alpha #:make-alpha #:alpha-p #:copy-alpha
    #:alpha-r #:alpha-f #:alpha-pc #:alpha-npc #:alpha-fpcr #:alpha-lock #:alpha-lock-addr
    #:alpha-pcc #:alpha-intr #:alpha-exc #:alpha-faddr #:alpha-exc-sum #:alpha-exc-mask
    #:alpha-shadow #:alpha-palfn #:alpha-stop #:alpha-refused
    ;; the encodings (defalpha.lisp, gen/opcodes.lisp)
    #:defalphaenc #:defalpha #:alpha-encoding #:alpha-encodings
    ;; the guest role (exec.lisp, pal.lisp, asm.lisp), per model: ev5-step, ev6-run ...
    #:alpha-pal-hook #:alpha-assemble
    ;; the canonical quiet NaN, for software completion (ieee.lisp)
    #:+canonical-nan-t+ #:+canonical-nan-s+
    ;; the host role (enc.lisp, cost.lisp)
    #:alpha-encoder-name #:alpha-emit32 #:alpha-insn-cycles #:alpha-insn-cost-units))
