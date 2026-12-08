;;;; x87x64.lisp - the x87 FPU of x86-64: x87stack.lisp's register stack and x87forms.lisp's forms, here.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; 64-bit mode's x87 is IA-32's: the same registers, the same instructions
;;;; and bytes, a REX prefix only reaching a memory operand's address ([SDM]
;;;; Vol. 1, 8.1 *(unverified: Vol. 1 is not pinned)*; tests/isa/x86's
;;;; x87diff runs the cases of the host's own x87, which runs them in 64-bit
;;;; mode, through x86-step). So the description is the one IA-32 defines,
;;;; here in x86-64's package; MXCSR_MASK 0000FFFFH (DAZ among the bits).
;;;; FXSAVE and FXRSTOR run by opcode (guest.lisp) on x87stack.lisp's image.

(in-package :isa.x86)

(define-x87-stack :x86)
(define-x87-forms :x86)
