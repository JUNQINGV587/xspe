;;;; vrbuild.lisp - the build the VR4300's recompiler tests stand in, before the MIPS files.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An HLE build with the bus, not interpreted (the machine's switches are
;;;; tests/isa/mips/vrhle.lisp's but the interp switch), its CPU the VR4300
;;;; (the model the recompiler runs, src/rec/mips.lisp). It comes right
;;;; after core, as a build's gen/build.lisp does: the MIPS description reads
;;;; the build when its macros expand (state.lisp, MIPS-BUS-PREFIX: an
;;;; LLE build's VR4300 reads through its data cache), so a build model that
;;;; comes later leaves the expansions before it an LLE build's.

(in-package :core)

(defmodel build :family build :role :build :machine :n64 :cpu :vr4300 :mode :hle :features (:hle :mips-bus))
