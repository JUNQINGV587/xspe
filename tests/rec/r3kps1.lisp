;;;; r3kps1.lisp - the build a test of the PS1's recompiler (tests/rec/r3kdiff.lisp) describes, whatever the tree's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after core, in place of the tree's build model: the PS1, its CPU the R3000A (the model the
;;;; recompiler runs), an HLE build with the bus, not interpreted (the interp switch off: the machine keeps its
;;;; code lines, src/sys/ps1/sched.lisp), so the test is the same in a tree configured with
;;;; -DXSPE_MACHINE_INTERP=ON.

(in-package :core)

(defmodel build :family build :role :build :machine :ps1 :cpu :r3000a :mode :hle :features (:hle :services :mips-bus))
