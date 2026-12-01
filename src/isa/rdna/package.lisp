;;;; package.lisp - the ISA.RDNA package: AMD's RDNA shader ISA (gfx10; a stub: encodings only).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.rdna
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:rdna #:make-rdna #:rdna-p #:copy-rdna
    #:rdna-sgpr #:rdna-vgpr #:rdna-scc #:rdna-wave64 #:rdna-mode #:rdna-status #:rdna-trapsts
    #:rdna-pc #:rdna-npc #:rdna-exc
    #:+exc-none+ #:+exc-illegal+ #:+rdna-lanes+ #:+rdna-vgprs+ #:rdna-vgpr-index
    #:+src-vcc-lo+ #:+src-vcc-hi+ #:+src-ttmp0+ #:+src-m0+ #:+src-null+ #:+src-exec-lo+ #:+src-exec-hi+
    #:+src-zero+ #:+src-sdwa+ #:+src-dpp16+ #:+src-dpp8+ #:+src-dpp8fi+ #:+src-vccz+ #:+src-execz+
    #:+src-scc+ #:+src-literal+ #:+src-vgpr0+
    ;; the encoding families and the opcode table (defrdna.lisp)
    #:defrdnafmt #:defrdnaenc #:rdna-format #:rdna-formats #:rdna-format-index #:rdna-format-fields
    #:rdna-encoding #:rdna-encodings #:rdna-field #:define-rdna-classifier
    ;; the run-time classifier (formats.lisp)
    #:rdna-format-of #:rdna-format-dwords))
