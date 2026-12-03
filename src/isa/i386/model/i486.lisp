;;;; i486.lisp - the IA-32 model i486: an Intel486 DX (the 386's instructions, the x87 on chip, the 486's own).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; :fpu   the x87 FPU on the chip (the Intel486 DX; the SX has none) *(unverified:
;;;;        the pinned SDM does not say it; Intel's i486 manuals do)*
;;;; :i486  BSWAP, CMPXCHG, XADD, INVD, INVLPG, WBINVD (model.lisp, [SDM])
;;;; No CPUID: "CPUID is not supported in early models of the Intel486
;;;; processor" [SDM] CPUID; this model is an early one. -march=i486.

(in-package :isa.i386)

(define-i386-model i486
  :doc "Intel486 DX: IA-32 with the x87 on chip and BSWAP, CMPXCHG, XADD, INVD, INVLPG, WBINVD"
  :base (:fpu :i486)
  :optional ()
  :march (((:fpu) . "i486")))
