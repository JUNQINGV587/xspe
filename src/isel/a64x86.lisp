;;;; a64x86.lisp - A64 -> x86-64: wide-space / lazy-NZCV client of the generic front (front.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(a64-x86-search a64-x86-tilings a64-x86-names *a64-x86-groups* verify-a64-x86 prove-a64-variant
            prove-a64-x86 print-a64-x86 print-a64-x86-proofs dump-a64-x86-tilings))

  (defvar *a64-x86-tilings* nil
    "precomputed A64 -> x86-64 plans when generated at build time")

  ;; The instructions the recompiler's plans are searched for (src/rec/a64x86.lisp), by group: the
  ;; sample isel_a64x86 proved before the recompiler took it, then a group of each kind. The search of
  ;; every A64 instruction does not end: adds-addsub-ext-32's fills ctil's cons container
  ;; (CTIL_MAX_CONS). A group comes in once its search ends and its plans are proved
  ;; (isel_a64x86); an instruction of no group runs in the interpreter, called from its block.
  (defparameter *a64-x86-groups*
    '((:sample isa.a64::ldr-64-uimm isa.a64::ldrb-uimm isa.a64::ldrsw-uimm isa.a64::ldr-64-post
       isa.a64::str-64-uimm isa.a64::str-32-uimm isa.a64::strb-uimm
       isa.a64::add-addsub-imm-64 isa.a64::orr-log-shift-64 isa.a64::movz-64 isa.a64::movk-64
       isa.a64::ands-log-shift-64 isa.a64::cbz-64 isa.a64::tbz isa.a64::b-uncond isa.a64::b-cond
       isa.a64::csel-64)
      ;; the integers whose every variant is proved (the 64-bit shifted-register sums at 20 times the
      ;; prover's budget: isel_a64x86) and holds on every sample: not yet the products (MADD ...
      ;; UMULH: unknown at the budget; MADD-64's and SMULH's proofs at 20 times it run out of
      ;; memory), the logical immediates (DecodeBitMasks: unsupported by the prover), UBFM, SBFM and
      ;; BFM but BFM-32 (no covering, or a variant the prover does not support), REV-32 (no covering),
      ;; SUBS and ADDS-32 of an extended register (their search fills ctil's cons container)
      (:integer isa.a64::add-addsub-imm-32 isa.a64::adds-addsub-imm-32 isa.a64::adds-addsub-imm-64
       isa.a64::sub-addsub-imm-32 isa.a64::sub-addsub-imm-64 isa.a64::subs-addsub-imm-32 isa.a64::subs-addsub-imm-64
       isa.a64::add-addsub-shift-32 isa.a64::adds-addsub-shift-32 isa.a64::sub-addsub-shift-32
       isa.a64::subs-addsub-shift-32 isa.a64::add-addsub-shift-64 isa.a64::adds-addsub-shift-64
       isa.a64::sub-addsub-shift-64 isa.a64::subs-addsub-shift-64
       isa.a64::add-addsub-ext-32 isa.a64::add-addsub-ext-64 isa.a64::sub-addsub-ext-32 isa.a64::sub-addsub-ext-64
       isa.a64::adds-addsub-ext-64
       isa.a64::and-log-shift-32 isa.a64::and-log-shift-64 isa.a64::ands-log-shift-32 isa.a64::orr-log-shift-32
       isa.a64::eor-log-shift-32 isa.a64::eor-log-shift-64 isa.a64::bic-log-shift-32 isa.a64::bic-log-shift-64
       isa.a64::orn-log-shift-32 isa.a64::orn-log-shift-64 isa.a64::eon-32 isa.a64::eon-64 isa.a64::bics-32
       isa.a64::bics-64
       isa.a64::movz-32 isa.a64::movn-32 isa.a64::movn-64 isa.a64::movk-32 isa.a64::bfm-32 isa.a64::extr-32
       isa.a64::extr-64
       isa.a64::sdiv-32 isa.a64::sdiv-64 isa.a64::udiv-32 isa.a64::udiv-64 isa.a64::lslv-32 isa.a64::lslv-64
       isa.a64::lsrv-32 isa.a64::lsrv-64 isa.a64::asrv-32 isa.a64::asrv-64 isa.a64::rorv-32 isa.a64::rorv-64
       isa.a64::adc-32 isa.a64::adc-64 isa.a64::adcs-32 isa.a64::adcs-64 isa.a64::sbc-32 isa.a64::sbc-64
       isa.a64::sbcs-32 isa.a64::sbcs-64
       isa.a64::cls-int-32 isa.a64::cls-int-64 isa.a64::clz-int-32 isa.a64::clz-int-64 isa.a64::rbit-int-32
       isa.a64::rbit-int-64 isa.a64::rev-64 isa.a64::rev16-int-32 isa.a64::rev16-int-64 isa.a64::rev32-int
       isa.a64::csel-32 isa.a64::csinc-32 isa.a64::csinc-64 isa.a64::csinv-32 isa.a64::csinv-64 isa.a64::csneg-32
       isa.a64::csneg-64 isa.a64::ccmp-reg-32 isa.a64::ccmp-reg-64 isa.a64::ccmn-reg-32 isa.a64::ccmn-reg-64
       isa.a64::ccmp-imm-32 isa.a64::ccmp-imm-64 isa.a64::ccmn-imm-32 isa.a64::ccmn-imm-64
       isa.a64::adr isa.a64::adrp)
      ;; the integer loads and stores: every size, sign and addressing form (unsigned and unscaled offsets,
      ;; pre and post-indexed, a register's offset, the literal), the loading pairs and the prefetches; not
      ;; yet the stores of a register's offset (no covering) and the storing pairs (two stores: the front
      ;; refuses them)
      (:loads-stores isa.a64::ldr-32-post isa.a64::ldr-32-pre isa.a64::ldr-32-uimm isa.a64::ldr-32-unscaled
       isa.a64::ldr-32-reg isa.a64::ldr-64-pre isa.a64::ldr-64-unscaled isa.a64::ldr-64-reg
       isa.a64::str-32-post isa.a64::str-32-pre isa.a64::str-32-unscaled isa.a64::str-64-post isa.a64::str-64-pre
       isa.a64::str-64-unscaled
       isa.a64::ldrb-post isa.a64::ldrb-pre isa.a64::ldrb-unscaled isa.a64::ldrb-reg isa.a64::ldrh-post
       isa.a64::ldrh-pre isa.a64::ldrh-uimm isa.a64::ldrh-unscaled isa.a64::ldrh-reg
       isa.a64::strb-post isa.a64::strb-pre isa.a64::strb-unscaled isa.a64::strh-post isa.a64::strh-pre
       isa.a64::strh-uimm isa.a64::strh-unscaled
       isa.a64::ldrsb-64-post isa.a64::ldrsb-64-pre isa.a64::ldrsb-64-uimm isa.a64::ldrsb-64-unscaled
       isa.a64::ldrsb-64-reg isa.a64::ldrsb-32-post isa.a64::ldrsb-32-pre isa.a64::ldrsb-32-uimm
       isa.a64::ldrsb-32-unscaled isa.a64::ldrsb-32-reg
       isa.a64::ldrsh-64-post isa.a64::ldrsh-64-pre isa.a64::ldrsh-64-uimm isa.a64::ldrsh-64-unscaled
       isa.a64::ldrsh-64-reg isa.a64::ldrsh-32-post isa.a64::ldrsh-32-pre isa.a64::ldrsh-32-uimm
       isa.a64::ldrsh-32-unscaled isa.a64::ldrsh-32-reg
       isa.a64::ldrsw-post isa.a64::ldrsw-pre isa.a64::ldrsw-unscaled isa.a64::ldrsw-reg
       isa.a64::ldr-lit-32 isa.a64::ldr-lit-64 isa.a64::ldrsw-lit
       isa.a64::ldp-32-post isa.a64::ldp-32-pre isa.a64::ldp-32-off isa.a64::ldp-64-post isa.a64::ldp-64-pre
       isa.a64::ldp-64-off isa.a64::ldpsw-post isa.a64::ldpsw-pre isa.a64::ldpsw-off isa.a64::ldnp-32 isa.a64::ldnp-64
       isa.a64::prfm-imm isa.a64::prfm-reg isa.a64::prfm-lit)
      ;; the branches: to a register (BR, BLR, RET), the call (BL), and the tests of a register the sample
      ;; has not (CBZ-32, CBNZ, TBNZ)
      (:branches isa.a64::br isa.a64::blr isa.a64::ret isa.a64::bl isa.a64::cbz-32 isa.a64::cbnz-32
       isa.a64::cbnz-64 isa.a64::tbnz)
      ;; Advanced SIMD's integer forms (src/isa/a64/vint.lisp), scalar and vector: the maps of whole
      ;; registers' elements (a64-vmap, simd.lisp), each a lane map the x86 lane tiles take, in both
      ;; arrangements (the 64-bit one is the whole map cut to its low half: match.lisp, VLANES-LE);
      ;; MAX, MIN, ABS and the negation of a sign-extended lane through their lane alternatives
      ;; (x86vec.lisp); SABA and UABA proved at 20 times the prover's budget (isel_a64x86). Not yet,
      ;; no covering: the halving sums and differences, PMUL, CLS, RBIT, the scalar ABS, the pairwise
      ;; forms of a vector, the across-lanes forms but ADDV and UADDLV, and the saturating forms
      ;; (FPSR.QC is set inside the lane)
      (:advsimd isa.a64::add-advsimd isa.a64::add-advsimd-single-simd isa.a64::sub-advsimd
       isa.a64::sub-advsimd-single-simd isa.a64::urhadd-advsimd isa.a64::smax-advsimd isa.a64::smin-advsimd
       isa.a64::umax-advsimd isa.a64::umin-advsimd isa.a64::sabd-advsimd isa.a64::uabd-advsimd
       isa.a64::saba-advsimd isa.a64::uaba-advsimd isa.a64::mla-advsimd-vec isa.a64::mls-advsimd-vec
       isa.a64::mul-advsimd-vec isa.a64::addp-advsimd-pair isa.a64::saddlp-advsimd isa.a64::uaddlp-advsimd
       isa.a64::sadalp-advsimd isa.a64::uadalp-advsimd isa.a64::addv-advsimd isa.a64::uaddlv-advsimd
       isa.a64::abs-advsimd-int-simd isa.a64::neg-advsimd isa.a64::neg-advsimd-int-simd isa.a64::clz-advsimd
       isa.a64::cnt-advsimd isa.a64::not-advsimd isa.a64::rev16-advsimd isa.a64::rev32-advsimd
       isa.a64::rev64-advsimd isa.a64::and-advsimd isa.a64::bic-advsimd-reg isa.a64::orr-advsimd-reg
       isa.a64::orn-advsimd isa.a64::eor-advsimd isa.a64::bsl-advsimd isa.a64::bit-advsimd isa.a64::bif-advsimd
       isa.a64::cmgt-advsimd-reg isa.a64::cmgt-advsimd-reg-int-simd isa.a64::cmge-advsimd-reg
       isa.a64::cmge-advsimd-reg-int-simd isa.a64::cmhi-advsimd isa.a64::cmhi-advsimd-int-simd
       isa.a64::cmhs-advsimd isa.a64::cmhs-advsimd-int-simd isa.a64::cmeq-advsimd-reg
       isa.a64::cmeq-advsimd-reg-bitwise-simd isa.a64::cmtst-advsimd isa.a64::cmtst-advsimd-bitwise-simd
       isa.a64::cmgt-advsimd-zero isa.a64::cmgt-advsimd-zero-bulk-simd isa.a64::cmge-advsimd-zero
       isa.a64::cmge-advsimd-zero-bulk-simd isa.a64::cmeq-advsimd-zero isa.a64::cmeq-advsimd-zero-bulk-simd
       isa.a64::cmle-advsimd isa.a64::cmle-advsimd-bulk-simd isa.a64::cmlt-advsimd
       isa.a64::cmlt-advsimd-lessthan-simd))
    "(group name ...) ...: the A64 instructions the recompiler takes plans for")

  (defun a64-x86-names ()
    "the instructions of every group of *A64-X86-GROUPS*, in order"
    (loop for g in *a64-x86-groups* append (cdr g)))

  (defun a64-x86-search (&optional names (strategy :cover) &key drop-flags)
    "A64 -> x86-64 variants via the generic DEFINSN front (GUEST-SEARCH)"
    (guest-search 'isa.a64::a64 (isel-host :x86)
                  :names names :strategy strategy :drop-flags drop-flags))

  (defun a64-x86-tilings ()
    "the recompiler's plans: A64-X86-SEARCH of its groups, from the build's search cache when it has
     them (PAIR-SEARCH); searched once in a run of ctil, so that a test reads the guards of the very
     plans the recompiler took (tests/rec/a64diff.lisp)"
    (or *a64-x86-tilings*
        (setq *a64-x86-tilings* (pair-search "A64 -> x86-64" (lambda () (a64-x86-search (a64-x86-names)))))))

  (defun verify-a64-x86 (name variant samples)
    (verify-guest-variant 'isa.a64::a64 (isel-host :x86) name variant samples))

  (defun prove-a64-variant (name variant)
    (prove-guest-variant 'isa.a64::a64 (isel-host :x86) name variant))

  (defun prove-a64-x86 (&optional (tilings (a64-x86-tilings)))
    (prove-guest-tilings 'isa.a64::a64 (isel-host :x86) tilings))

  (defun print-a64-x86 (&optional (samples 0) names)
    (print-guest-tilings 'isa.a64::a64 (isel-host :x86)
                         (if names (a64-x86-search names) (a64-x86-tilings))
                         :samples samples))

  (defun print-a64-x86-proofs (&optional names)
    (print-guest-proofs "a64 -> x86-64" 'isa.a64::a64 (isel-host :x86)
                        (if names (a64-x86-search names) (a64-x86-tilings))))

  (defun dump-a64-x86-tilings ()
    (dump-guest-tilings 'isel::*a64-x86-tilings* (a64-x86-search (a64-x86-names))
                        "a64x86pl.lisp - the A64 -> x86-64 plans of this build. GENERATED.")))
