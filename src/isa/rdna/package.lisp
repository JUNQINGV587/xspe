;;;; package.lisp - the ISA.RDNA package: AMD's RDNA shader ISA (gfx10: encodings, a decoder, semantics).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.rdna
  (:use :cl :core)
  (:export
    ;; the render-target tiling (tile.lisp)
    #:rt-tile-offset #:+tile-mode-render-target+
    ;; the descriptors' formats (desc.lisp)
    #:rdna-desc-format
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
    #:rdnas-hand #:rdna-int-valu #:rdna-float-valu #:rdna-forms-named
    ;; amdgpu DRM kernel interface (kmd.lisp) and GFX10 compute PM4 builder (pm4.lisp)
    #:amdgpu #:make-amdgpu #:amdgpu-open #:amdgpu-query-info #:amdgpu-ctx-create #:amdgpu-ctx-destroy
    #:amdgpu-syncobj-create #:amdgpu-syncobj-destroy #:amdgpu-bo-alloc #:amdgpu-bo-free
    #:amdgpu-submit #:amdgpu-wait-cs #:amdgpu-wait-syncobj #:amdgpu-close
    #:amdgpu-fd #:amdgpu-ctx #:amdgpu-device-id #:amdgpu-family #:amdgpu-cu-count
    #:amdgpu-gpu-counter-freq #:amdgpu-wave-size #:amdgpu-gc-major #:amdgpu-gc-minor
    #:amdgpu-ib-size-align #:amdgpu-compute-rings #:amdgpu-seq
    #:amdgpu-bo-va #:amdgpu-bo-map #:amdgpu-bo-handle #:amdgpu-bo-bytes
    #:host-amdgpu-map-write32 #:host-amdgpu-map-write64 #:host-amdgpu-map-read32 #:host-amdgpu-map-read64
    #:host-amdgpu-now-ns
    #:rdna-ib #:make-rdna-ib #:rdna-ib-pos #:rdna-ib-reset #:rdna-ib-emit #:rdna-ib-write-data32
    #:rdna-ib-cs-flush #:rdna-ib-release-ts #:rdna-ib-pad #:rdna-ib-dispatch-w32))
