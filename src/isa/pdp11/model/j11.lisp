;;;; j11.lisp - the PDP-11 model j11: the J-11 (KDJ11-A, the PDP-11/73; the 11/83 and 11/93 have the same chip).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] Appendix B, [SIMH] pdp11_cpumod.h (11/73): kernel,
;;;; supervisor and user mode, two sets of R0-R5, the 22-bit MMU with I/D
;;;; spaces (no trap modes), the fixed stack limit, PIRQ, SPL, CSM, TSTSET
;;;; and WRTLCK, MFPT (type 5). A double operand instruction with a
;;;; register source and a memory destination reads the source register
;;;; after the destination's address (MOV R,(R)+ stores the stepped R).
;;;; The FP11 instruction set is standard in the J-11's microcode
;;;; ([PDP11AH] 6): the FPJ11 accelerator makes it faster and adds nothing
;;;; a program sees, so it is not a model of its own.
;;;; The properties and features are model.lisp's.

(in-package :isa.pdp11)

(defmodel j11 :family pdp11
  :doc "the J-11 (KDJ11-A, PDP-11/73): 22-bit MMU, FP11 in microcode"
  :modes :ksu
  :psw-mask #o174777
  :mmu :kdj11
  :par-mask #o177777 :pdr-mask #o177516 :mmr0-mask #o160177 :mmr3-mask #o77
  :stack-limit :fixed
  :jmp-reg-vector #o10
  :fpu :fp11 :fp-option :j11
  :mfpt 5
  :features (:odd-trap :mxpy :halt-trap :regsets :pirq :sdsd :rti-trace))
(defisa j11 :width 16 :endian :little :state pdp11 :doc "PDP-11, the model j11")
