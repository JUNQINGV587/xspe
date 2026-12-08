;;;; cbcx86m.lisp - the C bitcode on x86-64: the host register map.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The first half of the cbc -> x86-64 pair (the glue is cbcx86.lisp): the
;;;; register map must be known before emit.lisp loads. The roles are the
;;;; PowerPC's (ppcx86m.lisp, docs/rec.md): r9 the base of guest memory (the
;;;; flat memory the bitcode reads, little-endian as x86), r10 the cbc state
;;;; struct (src/isa/cbc/state.lisp), r11-r15 the block's hot guest registers.

(in-package :rec)

(define-regmap :cbc
    ((:membase r9)
     (:context r10)
     (:gpr-alias r11 r12 r13 r14 r15)
     (:vec-scratch xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15)
     (:vec-alias)
     (:scratch rax rcx rdx rsi rdi r8 rbx rbp))
  :state isa.cbc::cbc)
