;;;; pdp1170.lisp - the PDP-11 model pdp1170: the PDP-11/70 (KB11-C), the 11/45's processor with 22-bit addresses, and the FP11-C.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11PH] [SIMH] pdp11_cpumod.h (11/70): the 11/45's programming
;;;; model with the 22-bit MMU (MMR3's 22-bit and Unibus map bits, 16-bit
;;;; PARs). The Unibus map, the cache and the memory system's registers
;;;; are the machine's. The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel pdp1170 :family pdp11
  :doc "the PDP-11/70 (KB11-C): 22-bit MMU, FP11-C"
  :modes :ksu
  :psw-mask #o174377
  :mmu :kt11c22
  :par-mask #o177777 :pdr-mask #o77717 :mmr0-mask #o171777 :mmr3-mask #o67
  :stack-limit :register
  :jmp-reg-vector #o10
  :fpu :fp11
  :mfpt nil
  :features (:odd-trap :mxpy :halt-trap :regsets :mmu-traps :pirq :rti-trace))
(defisa pdp1170 :width 16 :endian :little :state pdp11 :doc "PDP-11, the model pdp1170")
