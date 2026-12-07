;;;; alxpsp.lisp - the build a test of the PSP's recompiler (tests/rec/alxdiff.lisp) describes, whatever the tree's.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded right after core, in place of the tree's build model: the PSP, its CPU the Allegrex (the model the
;;;; recompiler runs), an HLE build with the bus, not interpreted (the interp switch off: the machine keeps its code
;;;; lines, src/sys/psp/bus.lisp), so the test is the same in a tree configured with -DXSPE_MACHINE_INTERP=ON.

(in-package :core)

(defmodel build :family build :role :build :machine :psp :cpu :allegrex :mode :hle :features (:hle :services :mips-bus))
