;;;; package.lisp - the ISA.RDNA package: AMD's RDNA shader ISA (gfx10: encodings, a decoder, semantics).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.rdna
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:rdna #:make-rdna #:rdna-p #:copy-rdna
    #:rdna-sgpr #:rdna-vgpr #:rdna-scc #:rdna-wave64 #:rdna-mode #:rdna-status #:rdna-trapsts
    #:rdna-pc #:rdna-npc #:rdna-exc
    #:+exc-none+ #:+exc-illegal+ #:+rdna-lanes+ #:+rdna-vgprs+ #:rdna-vgpr-index
    #:+src-vcc-lo+ #:+src-vcc-hi+ #:+src-ttmp0+ #:+src-m0+ #:+src-null+ #:+src-exec-lo+ #:+src-exec-hi+
    #:+src-zero+ #:+src-sdwa+ #:+src-dpp16+ #:+src-dpp8+ #:+src-dpp8fi+ #:+src-vccz+ #:+src-execz+
    #:+src-scc+ #:+src-literal+ #:+src-vgpr0+
    ;; the encoding families and the opcode table (defrdna.lisp)
    #:defrdnafmt #:defrdnaenc #:rdna-format #:rdna-formats #:rdna-format-index #:rdna-format-fields
    #:rdna-encoding #:rdna-encodings #:rdna-field #:define-rdna-classifier
    #:defrdnavop3 #:defrdnatail #:rdna-vop3-forms #:rdna-tail
    ;; the run-time classifier (formats.lisp) and the decoder (decode.lisp)
    #:rdna-format-of #:rdna-format-dwords #:rdna-decode #:rdna-insn-dwords #:rdna-say-op
    ;; the ROCm host's combinations (rop.lisp)
    #:*rocm-combinations* #:rocm-combination-roles #:rocm-rop-plan
    ;; the cost models (cost.lisp, cost/<vendor>/<family>/<chip>.lisp)
    #:defrdnacost #:*rdna-cost* #:rdna-op-cost-units
    ;; the code object ROCm loads (elf.lisp)
    #:rdna-code-object
    ;; semantics (sem.lisp, gen/sem-<table>.lisp)
    #:defrdnasem #:defrdnasem-hand #:find-rdna-sem #:rdna-sem-list #:rdnas-name #:rdnas-width #:rdnas-body
    #:rdnas-hand #:rdna-int-valu #:rdna-forms-named))
