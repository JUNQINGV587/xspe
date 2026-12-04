;;;; rp2a07.lisp - the Ricoh 2A07 (the PAL NES's CPU): the 2A03's core.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "CPU": the PAL part differs in its clock divider and its APU's
;;;; tables, not in its instructions.

(in-package :isa.m6502)

(defm6502 rp2a07
  :doc "Ricoh 2A07: the 2A03's core (PAL NES)"
  :features (:nmos :undoc)
  :insn-bits 24 :rwidth 8)
