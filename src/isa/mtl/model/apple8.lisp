;;;; apple8.lisp - Apple GPU Family 8 (M2, A15, A16) [MTLFST].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.mtl)

(defmodel apple8 :family mtl :isa mtl :role :gpu
  :doc "Apple GPU Family 8 (M2, A15, A16)"
  :endian :little
  :gpu-family 1008
  :max-sample-count 4
  :max-texture-2d 16384
  :max-residency-sets 32
  :max-argument-samplers 996
  :features (:metal4 :unified-memory :tbdr :programmable-blending
             :tile-shaders :imageblocks :raster-order-groups
             :residency-sets :argument-buffers-tier2 :argument-tables
             :command-allocators :barycentric-coords :mesh-shading
             :float-atomics :texture-atomics :raytracing :dynamic-libraries
             :astc-pixel-formats :memoryless-render-targets
             :counter-sampling-stage-boundary
             :sparse-depth-stencil :placement-sparse :query-texture-lod))
