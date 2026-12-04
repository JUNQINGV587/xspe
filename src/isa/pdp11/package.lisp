;;;; package.lisp - the ISA.PDP11 package: the DEC PDP-11 family on one description; its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.pdp11
  (:use :cl :core)
  (:export
    ;; CPU models (model.lisp, model/*.lisp)
    #:pdp11-models #:pdp11-model-isa #:with-pdp11-model
    #:lsi11 #:lsi11kev #:pdp1134 #:pdp1134f #:pdp1145 #:pdp1145f #:pdp1170 #:pdp1170f #:j11
    ;; the state (state.lisp): one struct for every model
    #:pdp11 #:make-pdp11 #:pdp11-p #:copy-pdp11
    #:pdp11-r #:pdp11-rset #:pdp11-stk #:pdp11-psw #:pdp11-pc #:pdp11-npc #:pdp11-ir #:pdp11-undo
    #:pdp11-exc #:pdp11-faddr #:pdp11-treq #:pdp11-stop #:pdp11-refused
    #:pdp11-irq #:pdp11-ivec #:pdp11-stklim #:pdp11-pirq #:pdp11-cpuerr
    #:pdp11-mmr0 #:pdp11-mmr1 #:pdp11-mmr2 #:pdp11-mmr3 #:pdp11-par #:pdp11-pdr
    #:pdp11-ac #:pdp11-fps #:pdp11-fec #:pdp11-fea #:pdp11-resets
    ;; the encodings (defpdp11.lisp, gen/opcodes.lisp)
    #:defpdp11enc #:defpdp11 #:pdp11-encoding #:pdp11-encodings
    ;; the guest role (exec.lisp, exc.lisp, asm.lisp), per model: lsi11-step, j11-run ...
    #:pdp11-assemble
    ;; the host role (enc.lisp, cost.lisp)
    #:pdp11-encoder-name #:pdp11-enc-spec #:pdp11-emit16 #:pdp11-insn-time #:pdp11-insn-cost-units))
