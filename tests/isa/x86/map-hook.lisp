;;;; map-hook.lisp - a test's build with the host map {4:28}, and a machine's own map for the x86
;;;; memory (DEFMEM-HOST-MAP, src/core/mem.lisp), which wins over the generic one: here the low 32 bits
;;;; XOR #x80000000 (tests/isa/x86/hostmap.lisp). Loaded after the ISA's package, before its other files.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(defmodel build :family build :role :build :machine :test :mode :hle :host-map :r4o28 :features ())

(defmacro test-host-map (a) `(logxor (ldb (byte 32 0) ,a) #x80000000))
(defmem-host-map isa.x86::x86 test-host-map)
