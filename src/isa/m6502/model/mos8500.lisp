;;;; mos8500.lisp - the MOS 8500 (the later Commodore 64's): the 6510 in HMOS-II, the same to a program.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MOS6510]: the 8500 is the 6510 made in another process; its instructions,
;;;; its bus cycles and its port are the 6510's *(unverified: the
;;;; undocumented opcodes' unstable constants may differ between parts,
;;;; [NMOS-NMS] "ANE")*.

(in-package :isa.m6502)

(defm6502 mos8500
  :doc "MOS 8500: the 6510 in HMOS-II"
  :features (:nmos :undoc :decimal :port)
  :insn-bits 24 :rwidth 8 :port-mask #x3F)
