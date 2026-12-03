;;;; package.lisp - the ISA.USSE package: the SGX543's USSE shader instructions (the PS Vita's GPU) and GXP programs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.usse
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:usse #:make-usse #:usse-p #:usse-temp #:usse-pa #:usse-sa #:usse-out #:usse-fpi #:usse-pred #:usse-idx
    #:usse-link #:usse-pc #:usse-npc #:usse-exc #:usse-why #:usse-killed #:usse-depth #:usse-depth-written
    #:usse-done #:usse-steps #:usse-ops #:usse-fragment #:usse-dependent #:usse-reset
    #:+usse-bank-words+ #:+exc-none+ #:+exc-illegal+ #:+exc-unsupported+
    ;; the operand model (ops.lisp)
    #:usse-ops #:make-usse-ops #:uo-bank #:uo-num #:uo-type #:uo-swz #:uo-flags #:uo-mask #:uo-count #:uo-mode
    #:uo-mult #:uo-inc #:uo-secondary #:uo-why #:usse-ops-reset-repeats #:usse-rep
    #:+b-temp+ #:+b-pa+ #:+b-out+ #:+b-sa+ #:+b-internal+ #:+b-special+ #:+b-global+ #:+b-const+ #:+b-imm+
    #:+b-index+ #:+b-indexed1+ #:+b-indexed2+ #:+b-pred+ #:+b-invalid+
    #:+t-i8+ #:+t-i16+ #:+t-i32+ #:+t-c10+ #:+t-f16+ #:+t-f32+ #:+t-u8+ #:+t-u16+ #:+t-u32+ #:+t-o8+ #:+t-unk+
    #:+sw-x+ #:+sw-y+ #:+sw-z+ #:+sw-w+ #:+sw-0+ #:+sw-1+ #:+sw-2+ #:+sw-h+ #:+sw-u+ #:+swz-xyzw+
    #:usse-type-size #:usse-float-type-p #:usse-signed-type-p #:usse-packed-count #:usse-const-bits
    #:usse-swizzle-constant #:usse-normalize-range #:usse-vec34-swizzle
    ;; the encodings and semantics (enc.lisp, sem*.lisp), the guest role (exec.lisp)
    #:defusse #:usse-execute #:usse-decode #:usse-step #:usse-run #:usse-predicate #:usse-insn-name
    #:usse-branch-p #:usse-branch-offset #:usse-sample #:usse-derivative
    ;; assembling (asm.lisp)
    #:usse-assemble #:usse-disassemble
    ;; GXP programs (gxp.lisp)
    #:gxp #:make-gxp #:gxp-parse #:gxp-run))
