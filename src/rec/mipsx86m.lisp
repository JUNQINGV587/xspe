;;;; mipsx86m.lisp - a MIPS CPU on x86-64 (the N64's VR4300, the PS2's R5900, the PS1's R3000A, the PSP's Allegrex): the register map.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The first part of the MIPS -> x86-64 pair (the glue is mips.lisp and the
;;;; machine's file): the register map must be known before emit.lisp loads.
;;;; The roles are the PowerPC's (ppcx86m.lisp, docs/rec.md): r9 the base of
;;;; guest memory (the N64's RDRAM at its physical address,
;;;; src/sys/n64/rdram.lisp; the PS1's RAM at its, src/sys/ps1/bus.lisp; the
;;;; PSP's at its, src/sys/psp/bus.lisp; the PS2's EE RAM at its,
;;;; src/sys/ps2/mem.lisp), r10 the state struct (src/isa/mips/state.lisp),
;;;; r11-r15 the block's hot guest registers, the XMM registers the vector
;;;; scratch (the emitter's tables need it; the R5900's PLZCW's plan takes
;;;; some). A guest GPR is as wide in its state as the build's CPU model has
;;;; it (:xlen): the VR4300's 64 bits, a host register whole
;;;; (src/isel/mipsx86.lisp), and the R5900's low 64 bits (its high 64,
;;;; gprhi, are the interpreter's); the R3000A's and the Allegrex's 32, its
;;;; 64-bit slot's low word (zero-extended there), loaded and stored alone.
;;;; The pc, npc and nnpc are 32-bit words; :npc-step 4: after an instruction
;;;; that does not branch, npc and nnpc are the pc + 4, as the step leaves
;;;; them (exec.lisp, emit.lisp's REC-NPC-SYNC). The block table has the
;;;; default size (2^20 slots).

(in-package :rec)

(defmacro define-mips-x86-regmap ()
  (let ((cpu (getf (find-model 'build nil) :cpu)))
    (unless (member cpu '(:vr4300 :r5900 :r3000a :allegrex))
      (error "the MIPS recompiler on x86-64 holds the VR4300's, the R5900's, the R3000A's and the Allegrex's registers: the build's CPU is ~S ~
              (the build model's :cpu, XSPE_MACHINE_CPU; cmake/recpairs.cmake's XSPE_REC_PAIR_MODELS_mipsx86)" cpu))
    `(define-regmap :mips
         ((:membase r9)
          (:context r10)
          (:gpr-alias r11 r12 r13 r14 r15)
          (:vec-scratch xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15)
          (:vec-alias)
          (:scratch rax rcx rdx rsi rdi r8 rbx rbp)
          (:gpr-bits ,(isa.mips::mips-model-prop :xlen cpu))
          (:pc-bits 32)
          (:npc-step 4)))))

(define-mips-x86-regmap)
