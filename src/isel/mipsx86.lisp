;;;; mipsx86.lisp - the VR4300 on x86-64: its coverings, proved.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair of the VR4300 (an N64 build's model of src/isa/mips) with the
;;;; x86-64 host (x86.lisp): for each instruction with one GPR result, each
;;;; conditional branch a block holds and each load it runs from RDRAM
;;;; (guest-mips.lisp), the guest side gives the value it writes, the generic
;;;; matcher covers it with the build's x86-64 tiles, priced by its cost
;;;; model, and PRINT-VR4300 (and -BRANCHES, -LOADS) of :x86 proves each plan
;;;; equal to what the instruction writes as symexec finds it (prove.lisp:
;;;; SAT), for every value of its registers and fields. The searches, proofs
;;;; and listings are the ones the IA-32 pair shares (guest-mips.lisp); this
;;;; file gives the host's terms.
;;;;
;;;; The host's terms. A guest GPR is 64 bits, as a host register is: (:reg
;;;; f) is a 64-bit leaf and a result is written whole, (wrap 64 v). A 32-bit
;;;; operation's (wrap 64 (sext 32 x)) is the cover's to find (a 32-bit form
;;;; and a sign extension), as every other form: this file states only the
;;;; guest's value. On IA-32 the same guest is two halves of 32 bits
;;;; (mipsi386.lisp).
;;;;
;;;;  - a conditional branch: its condition (b2i C) into nnpc, the 32-bit slot
;;;;    where a block keeps it (src/rec/mips.lisp);
;;;;  - a load from RDRAM: the address VA, 64 bits, which the block tests
;;;;    itself (a sign-extended 32-bit KSEG0 or KSEG1 address, aligned, in
;;;;    RDRAM), and the value V, the loaded bits as the register (:reg 64).
;;;;
;;;; A trap condition (ADD's overflow) is part of a plan, tested before it;
;;;; the recompiler leaves such an instruction to the interpreter (no plan
;;;; tests one yet), as on IA-32.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (define-vr4300-host :x86
    :title (lambda () "x86-64")
    :bits 64
    :value (lambda (insn dest e) (list (cons (list :gpr dest) (mips-normal `(wrap 64 ,e) insn 64))))
    :cond (lambda (insn c) (mips-normal `(b2i ,c) insn 64))
    :address (lambda (insn va base)
               (declare (ignore base))
               (list (cons '(:keep 0) (mips-normal `(wrap 64 ,va) insn 64))))))
