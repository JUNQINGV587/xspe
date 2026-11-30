;;;; package.lisp - the LPS3.REC package: the PPU recompiler (PPU -> x86-64 machine code).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.rec
  (:use :cl :lps3 :lps3.ppu :lps3.x86 :lps3.isel)
  (:export
    ;; the host register map (regmap.lisp)
    #:*rec-regmap* #:rec-reg
    ;; the run loop (run.lisp): a drop-in for ppu-run
    #:rec-run #:rec-run-one #:rec-reset #:rec-step #:rec-translate
    #:*rec-blocks* #:*rec-native* #:*rec-fallback* #:*rec-entered* #:*rec-enabled*
    ;; the emitters made from the isel plans (gen.lisp)
    #:rec-native #:rec-ends-block-p #:rec-hook-p #:rec-covered-names))
