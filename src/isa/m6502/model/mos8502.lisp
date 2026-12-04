;;;; mos8502.lisp - the MOS 8502 (the Commodore 128's): the 6510 with a 7-bit port, at 1 or 2 MHz.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MOS8502]: the port has P0-P6 (:port-mask #x7F). The 2 MHz mode is the
;;;; machine's clock (the C128's VIC-IIe), not the CPU's instructions.

(in-package :isa.m6502)

(defm6502 mos8502
  :doc "MOS 8502: the 6510 with a 7-bit I/O port"
  :features (:nmos :undoc :decimal :port)
  :insn-bits 24 :rwidth 8 :port-mask #x7F)
