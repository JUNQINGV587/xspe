;;;; apple-m5.lisp - Native Metal / AIR cost model apple-m5-metal, Apple M5 GPU.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Measured directly on Apple M5 (applegpu_g17g, 10-core GPU, 32-lane simdgroup,
;;;; Mac17,4, AC power, macOS 27.2.1 26B131, Metal 4 metalfe-32023.922.4) in ucas
;;;; PR scarletnx/ucas#653 (commit 90dcd03d, tests/apple-m5/results/2026-12-04-metal*):
;;;;   - Throughput: native .metal -> .air -> .metallib loaded with
;;;;     newLibraryWithData:error:, 60 mirrored ABBA cycles per test in Pass 1 and
;;;;     verified in Pass 2 (`apple_m5_metal`).
;;;;   - Latency: single 32-lane simdgroup dependent chains (`A=32` vs `64`,
;;;;     0.634 ns per half-step clock at ~1.577 GHz -> integer clocks: fadd/fmul/
;;;;     ffma/iadd/hadd/hfma 2, imul 5, exp2 7, fdiv/fsqrt 9, load/load-shared 47).
;;;;   - Hardware probes: 128 KiB L1/data working-set cliff (`cache 131072`),
;;;;     subTexelPrecisionBits 8, 12-bit bilinear filter weight grid.
;;;;   - API timings (ns): MTLCommandBuffer empty GPU 125.0 (wall 12541.0),
;;;;     single compute dispatch 1291.7, compute PSO switch + dispatch 649.1,
;;;;     compute buffer rebind + dispatch 636.1, single render draw 11000.0,
;;;;     render PSO + DSS switch + draw 182.4.

(in-package :isa.mtl)

(defcostmodel apple-m5-metal :isa :mtl :role :gpu :unit :fadd
  :doc "Apple M5 (applegpu_g17g, 10-core GPU, simdgroup 32) measured natively through Metal/AIR (ucas#653, tests/apple-m5): issue cost per operation relative to fadd (1.00 = 0.503 ps/step) and single-simdgroup serial clocks"
  :props (:ucas "apple_m5_metal"
          :ucas-commit "90dcd03d"
          :arch "applegpu_g17g"
          :simdgroup 32
          :subtexel 8
          :cache 131072
          :clock-ghz 1.577
          :api-ns (:cb-empty-gpu 125.0
                   :cb-empty-wall 12541.0
                   :compute-dispatch 1291.7
                   :compute-pso-switch 649.1
                   :compute-buf-rebind 636.1
                   :render-draw 11000.0
                   :render-pso-dss-switch 182.4))
  :rows
  ((:iadd (:x 2 1.02 nil nil :measured))
   (:logic (:x nil 0.98 nil nil :measured))
   (:shift (:x nil 2.13 nil nil :measured))
   (:imul (:x 5 2.04 nil nil :measured))
   (:idiv (:x nil 25.89 nil nil :measured))
   (:idivk (:x nil 3.59 nil nil :measured))
   (:cmp (:x nil 0.11 nil nil :measured))
   (:select (:x nil 0.88 nil nil :measured))
   (:minmax (:x nil 0.99 nil nil :measured))
   (:bitcnt (:x nil 1.02 nil nil :measured))
   (:conv (:x nil 1.08 nil nil :measured))
   (:bitcast (:x nil 0 nil nil :measured))
   (:fadd (:x 2 1 nil nil :measured))
   (:fmul (:x 2 1 nil nil :measured))
   (:fdiv (:x 9 1.04 nil nil :measured))
   (:fsqrt (:x 9 2 nil nil :measured))
   (:ftrans (:x 7 2 nil nil :measured))
   (:fpow (:x nil 4.13 nil nil :measured))
   (:load (:x 47 3.08 nil nil :measured))
   (:branch (:x nil 1.25 nil nil :measured))
   (:diverge (:x nil 0 nil nil :measured))
   (:barrier (:x nil 6.97 nil nil :measured))
   (:atomic-shared (:x nil 6.93 nil nil :measured))
   (:atomic-global (:x nil 28.73 nil nil :measured))
   (:store (:x nil 11.11 nil nil :measured))
   (:sdiv (:x nil 25.89 nil nil :derived))
   (:sdivk (:x nil 3.59 nil nil :derived))
   (:irem (:x nil 25.89 nil nil :derived))
   (:iremk (:x nil 3.59 nil nil :derived))
   (:srem (:x nil 25.89 nil nil :derived))
   (:sremk (:x nil 3.59 nil nil :derived))
   ;; Native Apple10 rates beyond the 25 Vulkan/ucas classes
   (:hadd (:x 2 0.51 nil nil :measured))
   (:hmul (:x nil 0.51 nil nil :measured))
   (:hfma (:x 2 0.55 nil nil :measured))
   (:umulhi (:x nil 3.11 nil nil :measured))
   (:load-shared (:x 47 4.09 nil nil :measured))
   (:store-shared (:x nil 1.95 nil nil :measured))
   (:simdgroup-barrier (:x nil 8.36 nil nil :measured))
   (:simd-sum (:x nil 7.25 nil nil :measured))
   (:simd-shuffle (:x nil 16.32 nil nil :measured))
   (:simd-shuffle-xor (:x nil 1.02 nil nil :measured))
   (:simdgroup-mm-f32 (:x nil 16.36 nil nil :measured))
   (:simdgroup-mm-f16 (:x nil 16.20 nil nil :measured))))
