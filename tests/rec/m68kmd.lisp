;;;; m68kmd.lisp - the build a test of the Mega Drive's recompiler (tests/rec/m68kdiff.lisp) describes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defmodel build :family build :role :build :machine :md :cpu :m68000 :mode :hle :features (:hle :services :m68k-bus))
