;;;; pdp1170.lisp - the PDP-11 model pdp1170: the PDP-11/70 (KB11-C) with 22-bit addresses, no floating point.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/70): the 11/45's
;;;; programming model with the 22-bit MMU (MMR3's 22-bit and Unibus map
;;;; bits, 16-bit PARs). The Unibus map, the cache and the memory system's
;;;; registers are the machine's.
;;;; No floating point option: 170000-177777 are reserved instructions
;;;; (vector 10, [PDP11AH] Appendix B item 35).
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel pdp1170 :family pdp11
  :doc "the PDP-11/70 (KB11-C): 22-bit MMU"
  :modes :ksu
  :psw-mask #o174377
  :mmu :kt11c22
  :par-mask #o177777 :pdr-mask #o77717 :mmr0-mask #o171777 :mmr3-mask #o67
  :stack-limit :register
  :jmp-reg-vector #o10
  :fpu nil :fp-option nil
  :mfpt nil
  :features (:odd-trap :mxpy :halt-trap :regsets :mmu-traps :pirq :rti-trace))
(defisa pdp1170 :width 16 :endian :little :state pdp11 :doc "PDP-11, the model pdp1170")
