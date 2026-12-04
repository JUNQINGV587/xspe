;;;; apple7.lisp - Apple GPU Family 7 (M1, A14): Metal 4 baseline [MTLFST].
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.mtl)

(defmodel apple7 :family mtl :isa mtl :role :gpu
  :doc "Apple GPU Family 7 (M1, A14; Metal 4 baseline)"
  :endian :little
  :gpu-family 1007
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
             :counter-sampling-stage-boundary))
