;;;; x87.lisp - the x87 FPU of IA-32: src/isa/x86/x87stack.lisp's register stack, its tags and status, here.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The description is src/isa/x86/x87stack.lisp, one text for every x86
;;;; mode; here it is defined in the package of IA-32's mode, with the Pentium III's
;;;; MXCSR_MASK, the MXCSR bits it has: 0000FFBFH, no DAZ *(unverified:
;;;; [SDM] FXSAVE gives 0000FFBFH as the default of a processor that writes
;;;; 0)*.

(in-package :isa.i386)

(define-x87-stack :i386 :mxcsr-mask #xFFBF)
