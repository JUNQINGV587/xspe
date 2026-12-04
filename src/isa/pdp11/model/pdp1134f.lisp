;;;; pdp1134f.lisp - the PDP-11 model pdp1134f: the PDP-11/34A with the FP11-A floating point processor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/34): kernel and user
;;;; mode, the 18-bit MMU without I/D spaces, supervisor mode or MMR3; the
;;;; fixed stack limit (400); the EIS, MTPS and MFPS. JMP or JSR to a
;;;; register traps to 4, HALT in user mode to 10.
;;;; The FP11-A (fpp.lisp) is the 11/34A's option [PDP11PH] "Floating
;;;; Point Processors".
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel pdp1134f :family pdp11
  :doc "the PDP-11/34A (KD11-E): KT11-D MMU, FP11-A"
  :modes :ku
  :psw-mask #o170377
  :mmu :kt11d
  :par-mask #o7777 :pdr-mask #o77516 :mmr0-mask #o160557 :mmr3-mask 0
  :stack-limit :fixed
  :jmp-reg-vector #o4
  :fpu :fp11 :fp-option :fp11a
  :mfpt nil
  :features (:odd-trap :mxpy :rti-trace))
(defisa pdp1134f :width 16 :endian :little :state pdp11 :doc "PDP-11, the model pdp1134f")
