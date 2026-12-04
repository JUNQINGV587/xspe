;;;; pdp1145f.lisp - the PDP-11 model pdp1145f: the PDP-11/45 with the FP11-B floating point processor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/45): kernel,
;;;; supervisor and user mode, two sets of R0-R5, the 18-bit MMU with I/D
;;;; spaces and the PDR's trap modes, the stack limit register, PIRQ, SPL.
;;;; JMP or JSR to a register traps to 10, HALT outside kernel mode to 4.
;;;; The FP11-B (fpp.lisp) is the 11/45's option *(unverified: [PDP11PH]
;;;; (1979) lists the FP11-A, -C, -E and -F only)*.
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel pdp1145f :family pdp11
  :doc "the PDP-11/45 (KB11-A): KT11-C MMU, FP11-B"
  :modes :ksu
  :psw-mask #o174377
  :mmu :kt11c
  :par-mask #o7777 :pdr-mask #o77717 :mmr0-mask #o171777 :mmr3-mask #o7
  :stack-limit :register
  :jmp-reg-vector #o10
  :fpu :fp11 :fp-option :fp11b
  :mfpt nil
  :features (:odd-trap :mxpy :halt-trap :regsets :mmu-traps :pirq :rti-trace))
(defisa pdp1145f :width 16 :endian :little :state pdp11 :doc "PDP-11, the model pdp1145f")
