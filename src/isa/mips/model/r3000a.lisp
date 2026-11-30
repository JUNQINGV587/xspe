;;;; r3000a.lisp - the MIPS model of the PS1's CPU (and of the PS2's IOP): an LSI CW33300, an R3000A core.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MIPS I, 32-bit registers, little-endian [R3000] [PSXSPX]. What the PS1's
;;;; core implements or leaves out:
;;;;   :load-delay  a load's result is not seen by the next instruction (the
;;;;                load delay slot, [R3000] 2.5; state.lisp SET-GPR-LOAD,
;;;;                exec.lisp)
;;;;   :gte         coprocessor 2 is the Geometry Transformation Engine
;;;;                [PSXSPX] "GTE"
;;;; It has no FPU (coprocessor 1) and no TLB: the encodings of MIPS I that
;;;; use them are in the table (gen/opcodes.lisp) but have no semantics here,
;;;; so the interpreter raises a reserved instruction for them.

(in-package :isa.mips)

(defmipsmodel r3000a
  :doc "LSI CW33300 (R3000A core): the PS1's CPU and the PS2's IOP, MIPS I"
  :level 1
  :xlen 32
  :features (:load-delay :gte))
