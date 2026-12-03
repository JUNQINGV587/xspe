;;;; map-flat.lisp - a test's build with the host map :flat (in place of <build>/gen/build.lisp's), loaded
;;;; before the ISA so that its memory accesses expand with it (tests/isa/x86/hostmap.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defmodel build :family build :role :build :machine :test :mode :hle :host-map :flat :features ())
