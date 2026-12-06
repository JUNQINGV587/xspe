;;;; hostzen3.lisp - a build CPU with AVX2 and no AVX-512 (Zen 3's features), for the tests of what such a
;;;; host covers (tests/isel/tests.cmake)
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.x86)

(defmodel host :family x86 :isa x86 :role :host :vendor "AuthenticAMD" :cpu-family 25 :cpu-model 33 :march "znver3"
  :source "tests/isel/hostzen3.lisp"
  :features (:sse :sse2 :sse3 :ssse3 :sse4-1 :sse4-2 :popcnt :pclmulqdq :aes :avx :avx2 :fma :f16c :bmi1 :bmi2 :lzcnt
             :movbe :adx :rdrand :rdseed :sha :vaes :xsave))
