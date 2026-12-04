;;;; pdp1134.lisp - the PDP-11 model pdp1134: the PDP-11/34A (KD11-E) and its KT11-D MMU, no floating point.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/34): kernel and user
;;;; mode, the 18-bit MMU without I/D spaces, supervisor mode or MMR3; the
;;;; fixed stack limit (400); the EIS, MTPS and MFPS. JMP or JSR to a
;;;; register traps to 4, HALT in user mode to 10.
;;;; No floating point option: 170000-177777 are reserved instructions
;;;; (vector 10, [PDP11AH] Appendix B item 35).
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel pdp1134 :family pdp11
  :doc "the PDP-11/34A (KD11-E): KT11-D MMU"
  :modes :ku
  :psw-mask #o170377
  :mmu :kt11d
  :par-mask #o7777 :pdr-mask #o77516 :mmr0-mask #o160557 :mmr3-mask 0
  :stack-limit :fixed
  :jmp-reg-vector #o4
  :fpu nil :fp-option nil
  :mfpt nil
  :features (:odd-trap :mxpy :rti-trace))
(defisa pdp1134 :width 16 :endian :little :state pdp11 :doc "PDP-11, the model pdp1134")
