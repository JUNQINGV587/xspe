;;;; apple9.lisp - Apple GPU Family 9 (M3, M4, A17 Pro, A18) [MTLFST].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.mtl)

(defmodel apple9 :family mtl :isa mtl :role :gpu
  :doc "Apple GPU Family 9 (M3, M4, A17 Pro, A18)"
  :endian :little
  :gpu-family 1009
  :max-sample-count 4
  :max-texture-2d 16384
  :max-residency-sets 32
  :max-argument-samplers 500000
  :features (:metal4 :unified-memory :tbdr :programmable-blending
             :tile-shaders :imageblocks :raster-order-groups
             :residency-sets :argument-buffers-tier2 :argument-tables
             :command-allocators :barycentric-coords :mesh-shading
             :float-atomics :texture-atomics :raytracing :dynamic-libraries
             :astc-pixel-formats :memoryless-render-targets
             :counter-sampling-stage-boundary
             :sparse-depth-stencil :placement-sparse :query-texture-lod
             :int64-atomics :bc-pixel-formats :float32-filtering
             :indirect-mesh-draw :render-memory-barriers-icb))
