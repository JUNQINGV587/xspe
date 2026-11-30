;;;; package.lisp - the LPS3.ISEL package: guest-to-host instruction selection by semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.isel
  (:use :cl :lps3)
  (:export
    #:canon #:lift-immediates #:unify #:spu-matches #:print-spu-matches #:spu-tilings #:print-spu-tilings #:*tile-cost*
    ;; PPU -> x86-64 (x86sel.lisp), for the recompiler (src/rec)
    #:ppu-x86-tilings #:ppu-writes #:ppu-guards #:print-ppu-x86 #:plan-ssa))
