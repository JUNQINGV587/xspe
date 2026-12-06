;;;; agbbuild.lisp - a build model with :agb-2d, loaded before src/isa/nds2d for the nds2d_agb test.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What cmake/switch.cmake writes for a GBA build (src/sys/gba/machine.cmake sets the agb-2d switch): the
;;;; 2D engine is then the GBA's display.

(in-package :core)

(defmodel build :family build :role :build :mode :hle :features (:agb-2d))
