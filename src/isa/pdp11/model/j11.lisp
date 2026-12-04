;;;; j11.lisp - the PDP-11 model j11: the J-11 (KDJ11-A, the PDP-11/73; the 11/83 and 11/93 have the same chip) with the FPJ11.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11PH] [SIMH] pdp11_cpumod.h (11/73): kernel, supervisor and user
;;;; mode, two sets of R0-R5, the 22-bit MMU with I/D spaces (no trap
;;;; modes), the fixed stack limit, PIRQ, SPL, CSM, TSTSET and WRTLCK,
;;;; MFPT (type 5); the FPJ11 (gas's 11/73). A double operand instruction
;;;; with a register source and a memory destination reads the source
;;;; register after the destination's address (MOV R,(R)+ stores the
;;;; stepped R). The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel j11 :family pdp11
  :doc "the J-11 (KDJ11-A, PDP-11/73): 22-bit MMU, FPJ11"
  :modes :ksu
  :psw-mask #o174777
  :mmu :kdj11
  :par-mask #o177777 :pdr-mask #o177516 :mmr0-mask #o160177 :mmr3-mask #o77
  :stack-limit :fixed
  :jmp-reg-vector #o10
  :fpu :fp11
  :mfpt 5
  :features (:odd-trap :mxpy :halt-trap :regsets :pirq :sdsd :rti-trace))
(defisa j11 :width 16 :endian :little :state pdp11 :doc "PDP-11, the model j11")
