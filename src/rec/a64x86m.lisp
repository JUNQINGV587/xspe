;;;; a64x86m.lisp - A64 on x86-64: the host register map.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The first half of the A64 -> x86-64 pair (the glue is a64x86.lisp): the
;;;; register map must be known before emit.lisp loads. The roles are the
;;;; PowerPC's (ppcx86m.lisp, docs/rec.md): r9 the base of guest memory, here
;;;; the wide space (the unix resolute's reservation of 2^39 bytes, which a
;;;; block gets as its second argument: host-code-run-wide), r10 the A64 state
;;;; struct (src/isa/a64/state.lisp), r11-r15 the block's hot guest registers
;;;; (X0-X30 and the SP, 64 bits each). All sixteen XMM registers are the
;;;; vector scratch: no V register is kept in one across instructions yet.

(in-package :rec)

(define-regmap :a64
    ((:membase r9)
     (:context r10)
     (:gpr-alias r11 r12 r13 r14 r15)
     (:vec-scratch xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15)
     (:vec-alias)
     (:scratch rax rcx rdx rsi rdi r8 rbx rbp))
  :state isa.a64::a64)
