;;;; apple11.lisp - Apple GPU Family 11 (M6) [MTLFST].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.mtl)

(defmodel apple11 :family mtl :isa mtl :role :gpu
  :doc "Apple GPU Family 11 (M6)"
  :endian :little
  :gpu-family 1011
  :max-sample-count 8
  :max-texture-2d 32768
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
             :indirect-mesh-draw :render-memory-barriers-icb
             :sampler-minmax-reduction :sampler-lod-bias :depth-bounds-testing
             :msaa-8x :texture-32k
             :fp32-denormals :rgb-pixel-formats :forward-progress
             :inf-nan-interpolation))
