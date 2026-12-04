;;;; pdp1170f.lisp - the PDP-11 model pdp1170f: the PDP-11/70 with the FP11-C floating point processor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/70): the 11/45's
;;;; programming model with the 22-bit MMU (MMR3's 22-bit and Unibus map
;;;; bits, 16-bit PARs). The Unibus map, the cache and the memory system's
;;;; registers are the machine's.
;;;; The FP11-C (fpp.lisp) is the 11/70's option [PDP11PH] "Floating
;;;; Point Processors".
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel pdp1170f :family pdp11
  :doc "the PDP-11/70 (KB11-C): 22-bit MMU, FP11-C"
  :modes :ksu
  :psw-mask #o174377
  :mmu :kt11c22
  :par-mask #o177777 :pdr-mask #o77717 :mmr0-mask #o171777 :mmr3-mask #o67
  :stack-limit :register
  :jmp-reg-vector #o10
  :fpu :fp11 :fp-option :fp11c
  :mfpt nil
  :features (:odd-trap :mxpy :halt-trap :regsets :mmu-traps :pirq :rti-trace))
(defisa pdp1170f :width 16 :endian :little :state pdp11 :doc "PDP-11, the model pdp1170f")
