;;;; apple-m5.lisp - Apple Silicon (M5) GPU cost model air-apple-m5 for AIR shader operations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Calibrated directly on Apple M5 (applegpu_g17g, 10-core GPU, 32-lane
;;;; simdgroup, macOS 27.2.1, Metal 4) in ucas PR scarletnx/ucas#653
;;;; (commit 90dcd03d), matching src/isa/mtl/cost/apple-m5.lisp.

(in-package :isa.air)

(defcostmodel air-apple-m5 :isa :air :role :gpu :unit :fadd
  :doc "Apple M5 (applegpu_g17g, 10-core GPU, simdgroup 32) measured natively through Metal/AIR (ucas#653): issue cost per AIR op relative to fadd"
  :props (:ucas "apple_m5_metal"
          :ucas-commit "90dcd03d"
          :arch "applegpu_g17g"
          :simdgroup 32
          :subtexel 8
          :cache 131072
          :clock-ghz 1.577)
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
   (:f64 (:x nil 32.375 nil nil :derived))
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
   (:brev (:x nil 1.02 nil nil :derived))
   (:mulhi (:x nil 3.11 nil nil :measured))
   (:hadd (:x 2 0.51 nil nil :measured))
   (:hmul (:x nil 0.51 nil nil :measured))
   (:hfma (:x 2 0.55 nil nil :measured))
   (:tex-fetch (:x nil 32.1975 nil nil :derived))
   (:tex-sample (:x nil 21.625 nil nil :derived))
   (:sg-deriv (:x nil 3.25 nil nil :derived))
   (:simdgroup-barrier (:x nil 8.36 nil nil :measured))))
