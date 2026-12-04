;;;; package.lisp - the ISA.MTL package: Metal 4 GPU host described as an ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.mtl
  (:use :cl :core)
  (:export
    ;; registry, descriptors, commands, and layouts (registry.lisp, layout.lisp)
    #:mtl-value #:mtl-sizeof #:mtl-offsetof
    #:mtl-find-type #:mtl-find-value #:mtl-find-member
    #:mtl-find-descriptor #:mtl-find-command #:mtl-find-format
    #:mtl-format-feature-p
    #:*mtl-types* #:*mtl-type-list* #:*mtl-descriptors* #:*mtl-descriptor-list*
    #:*mtl-commands* #:*mtl-command-list* #:*mtl-formats* #:*mtl-format-support*
    #:mtl-desc-struct #:*mtl-desc-structs*
    ;; build-time limits, features, and family constants (limits.lisp)
    #:mtl-limit #:mtl-feature #:mtl-family #:mtl-family-at-least
    #:mtl-limit-value #:*mtl-limits* #:*mtl-limits-source* #:*mtl-limits-family*
    #:*mtl-limits-info*
    ;; arena and flat descriptor buffer (arena.lisp)
    #:mtl-arena #:make-mtl-arena #:mtla-init #:mtla-reset #:mtla-overflow
    #:mtla-top #:mtla-base #:mtla-off #:mtl-alloc #:mtl-set #:mtl-read #:mtl-elt
    ;; Metal 4 ISA, reference model, enum maps, and defmodel features (defmtl.lisp, pipe.lisp)
    #:defmtl #:mtl-model #:make-mtl-model #:mtlm-arena #:mtlm-gfx
    #:mtlm-pipes #:mtlm-pipe-count #:mtlm-ds-states #:mtlm-ds-count #:mtlm-ds-handle
    #:mtlm-residency-count #:mtlm-used-resources
    #:mtlm-color-store-actions #:mtlm-depth-store-action #:mtlm-stencil-store-action
    #:mtlm-color-storage-modes #:mtlm-depth-storage-mode
    #:mtl-sem-body #:mtl-writes #:mtl->gfx #:gfx->mtl #:mtl-topology-class
    #:gfx->mtl-write-mask #:mtl->gfx-write-mask
    #:mtl-storage-mode-for-usage #:mtl-programmable-blending-p #:mtl-residency-sets-p
    #:*mtl-pipeline-writes* #:*mtl-depth-stencil-writes*
    #:mtl-pipeline-bake #:mtl-depth-stencil-bake #:mtl-pipeline-apply #:mtl-depth-stencil-apply
    ;; cost model and state-change/operation planner (cost.lisp)
    #:mtl-cost-class #:mtl-cost #:*mtl-cost-hook* #:*mtl-cost-classes*
    #:mtl-field-writers #:mtl-pipeline-field-p #:mtl-depth-stencil-field-p
    #:mtl-state-change-plan #:mtl-op-commands #:mtl-op-plans #:mtl-op-plan
    #:mtl-format-op-plan #:mtl-on #:mtl-op-case #:mtl-key-hash #:host-mtl-on
    ;; pixel and vertex formats (format.lisp)
    #:mtl-format-of #:mtl-format-transform #:mtl-format-host-bytes
    #:mtl-texture-channel #:mtl-repack #:mtl-srgb-format #:mtl-depth-format-p
    #:mtl-vertex-format-of #:mtl-format-report #:mtl-plan #:mtl-guest-formats
    ;; host interface, reference trace, and run-time emitters (host.lisp, emit.lisp, sampler.lisp)
    #:*mtl-trace* #:*mtl-reference-model* #:*mtl-reference-off* #:*mtl-hosts*
    #:define-mtl-host
    #:mtl-emit-viewport #:mtl-emit-scissor #:mtl-emit-raster #:mtl-emit-fill-mode
    #:mtl-emit-depth-clip #:mtl-emit-depth-bias #:mtl-emit-depth-bounds
    #:mtl-emit-stencil-reference #:mtl-emit-blend-constants
    #:mtl-emit-bind-pipeline #:mtl-emit-bind-depth-stencil #:mtl-emit-vertex-buffer
    #:mtl-emit-begin-rendering #:mtl-emit-end-rendering
    #:mtl-emit-draw #:mtl-emit-draw-indexed
    #:mtl-emit-render-pipeline #:mtl-emit-depth-stencil
    #:mtl-emit-library #:mtl-emit-residency-set
    #:mtl-address-mode #:mtl-border-color #:mtl-filter
    #:mtl-emit-sampler #:mtl-emit-texture-view #:mtl-emit-argument-table))
