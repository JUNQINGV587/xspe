;;;; generic.lisp - AIR GPU cost model air-generic-gpu, median of GPUs measured by ucas.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Derived from ucas 80a398c4 median across gt1030 (gp108), rtx3060ti
;;;; (ga104), steamdeck (vangogh), rtx4090 (ad102), and apple-m5 (m5), matching
;;;; src/isa/spirv/cost/generic.lisp, expressed for :isa :air :role :gpu.

(in-package :isa.air)

(defcostmodel air-generic-gpu :isa :air :role :gpu :unit :fadd
  :doc "generic GPU AIR shader cost model (median of GP108, GA104, Vangogh, AD102, Apple M5): issue cost per AIR op relative to fadd"
  :props (:ucas-median ("gp108" "ga104" "vangogh" "ad102" "m5")
          :folds ()
          :fuse ())
  :rows
  ((:iadd (:x 5 1.02 nil nil :median-5))
   (:logic (:x nil 1 nil nil :median-5))
   (:shift (:x 4.5 2 nil nil :median-5))
   (:imul (:x 6 2.02 nil nil :median-5))
   (:idiv (:x nil 27.49 nil nil :median-5))
   (:idivk (:x nil 5.42 nil nil :median-5))
   (:cmp (:x nil 1.3 nil nil :median-5))
   (:select (:x nil 1.625 nil nil :median-5))
   (:minmax (:x nil 1.08 nil nil :median-5))
   (:bitcnt (:x nil 3 nil nil :median-5))
   (:conv (:x nil 2.48 nil nil :median-5))
   (:bitcast (:x nil 0 nil nil :median-5))
   (:fadd (:x 4.5 1 nil nil :median-5))
   (:fmul (:x 4.5 1 nil nil :median-5))
   (:fdiv (:x nil 3.68 nil nil :median-5))
   (:fsqrt (:x 15.1 4 nil nil :median-5))
   (:ftrans (:x 16.1 4 nil nil :median-5))
   (:fpow (:x 26.35 8 nil nil :median-5))
   (:f64 (:x nil 32.375 nil nil :median-5))
   (:load (:x nil 6.875 nil nil :median-5))
   (:branch (:x nil 6.25 nil nil :median-5))
   (:diverge (:x nil 10.26 nil nil :median-5))
   (:barrier (:x nil 8.05 nil nil :median-5))
   (:atomic-shared (:x nil 7.32 nil nil :median-5))
   (:atomic-global (:x nil 48.24 nil nil :median-5))
   (:store (:x nil 18.71 nil nil :median-5))
   (:sdiv (:x nil 36 nil nil :median-5))
   (:sdivk (:x nil 18.02 nil nil :median-5))
   (:irem (:x nil 31.94 nil nil :median-5))
   (:iremk (:x nil 12.69 nil nil :median-5))
   (:srem (:x nil 39.75 nil nil :median-5))
   (:sremk (:x nil 25.75 nil nil :median-5))
   (:brev (:x nil 3 nil nil :median-5))
   (:mulhi (:x nil 3.11 nil nil :derived))
   (:tex-fetch (:x nil 32.1975 nil nil :median-4))
   (:tex-sample (:x nil 21.625 nil nil :median-4))
   (:sg-deriv (:x nil 3.25 nil nil :median-4))
   (:simdgroup-barrier (:x nil 8.05 nil nil :derived))))
