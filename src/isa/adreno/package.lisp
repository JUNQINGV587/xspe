;;;; package.lisp - the ISA.ADRENO package: Qualcomm's Adreno GPUs (a6xx, a7xx, a8xx): registers, PM4 packets, ir3.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.adreno
  (:use :cl :core)
  (:export
    ;; the model (model/<name>.lisp)
    #:adreno-model #:adreno-chip #:ir3-gen
    ;; the register database (defregs.lisp, gen/regs.lisp)
    #:defadreno-enum #:defadreno-bitset #:defadreno-domain #:defadreno-reg #:defadreno-array
    #:adreno-reg-spec #:adreno-array-spec #:adreno-member-spec #:adreno-reg-fields #:adreno-field-spec
    #:adreno-enum-value-of #:adreno-reg-name-at #:adreno-enum-name-of
    #:adreno-reg #:adreno-reg-value #:adreno-field #:adreno-enum-value
    ;; the command processor's packets (pm4.lisp)
    #:adreno-odd-parity #:adreno-pkt4 #:adreno-pkt7 #:adreno-pkt-type #:adreno-pkt4-reg #:adreno-pkt4-count
    #:adreno-pkt7-op #:adreno-pkt7-count #:adreno-pkt-valid #:adreno-op #:adreno-op-name
    ;; ir3, the shader ISA (defir3.lisp, gen/ir3.lisp, ir3.lisp)
    #:defir3-enum #:defir3-expr #:defir3-root #:defir3-leaf
    #:ir3-leaves #:ir3-leaf #:ir3-leaf-name #:ir3-leaf-fields #:ir3-type-leaves
    #:ir3-decode #:ir3-say-op #:ir3-encode #:ir3-field #:ir3-encode-ct #:ir3-fields-ct
    ;; the formats (format.lisp)
    #:adreno-format #:adreno-vertex-format #:adreno-format-rows #:adreno-formats-not-described
    #:adreno-format-parse #:adreno-swap-channels
    ;; the graphics host (host.lisp)
    #:a6xx #:make-a6xx #:a6xx-regs #:a6xx-gfx #:a6xx-draws #:a6xx-indices #:a6xx-unknown #:a6xx-bad
    #:defa6xx #:a6xx-apply #:a6xx-cp-run #:a6xx-sems #:a6xx-state-value #:a6xx-dynamic-place-p #:adreno->gfx #:adreno-packet-field
    #:*a6xx-unknown-values*))
