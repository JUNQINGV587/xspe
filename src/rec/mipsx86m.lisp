;;;; mipsx86m.lisp - the VR4300 on x86-64: the host register map, and the plans the shared glue takes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The first part of the VR4300 -> x86-64 pair (the glue is mips.lisp and
;;;; mipsx86.lisp): the register map must be known before emit.lisp loads.
;;;; The roles are the PowerPC's (ppcx86m.lisp, docs/rec.md): r9 the base of
;;;; guest memory, where the N64's RDRAM is at its physical address
;;;; (src/sys/n64/rdram.lisp), r10 the state struct (src/isa/mips/state.lisp),
;;;; r11-r15 the block's hot guest registers, the XMM registers the vector
;;;; scratch (the emitter's tables need it; no VR4300 plan takes one). A
;;;; guest GPR is 64 bits in the state and in a host register
;;;; (src/isel/mipsx86.lisp); the pc, npc and nnpc are 32-bit words (an HLE
;;;; build); :npc-step 4: between two instructions that do not branch, npc
;;;; is the pc + 4 and nnpc the pc + 8 (the delay slot's bookkeeping,
;;;; exec.lisp). The block table has the default size (2^20 slots).

(in-package :rec)

(define-regmap :vr4300
    ((:membase r9)
     (:context r10)
     (:gpr-alias r11 r12 r13 r14 r15)
     (:vec-scratch xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15)
     (:vec-alias)
     (:scratch rax rcx rdx rsi rdi r8 rbx rbp)
     (:gpr-bits 64)
     (:pc-bits 32)
     (:npc-step 4)))

;; the isel plans the VR4300's shared glue takes on this host (mips.lisp, VR4300-PLANS)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *vr4300-plans*
    '(:insns isel:vr4300-x86-variants :branches isel:vr4300-x86-branch-variants
      :loads isel:vr4300-x86-load-variants)))
