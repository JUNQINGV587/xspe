;;;; package.lisp - the LPS3.PPU package: the PPU (PowerPC 64 + VMX); exports the state contract other areas use.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.ppu
  (:use :cl :lps3)
  (:export
    #:ppu #:make-ppu #:ppu-p #:copy-ppu #:ppu-gpr #:ppu-fpr #:ppu-vr #:ppu-cr #:ppu-lr #:ppu-ctr
    #:ppu-xer #:ppu-fpscr #:ppu-vscr #:ppu-pc #:ppu-npc #:ppu-reserve-addr #:ppu-reserve-valid
    #:ppu-reserve-data #:ppu-vrsave #:ppu-exc #:ppu-fpx #:lv2-syscall #:hle-trap #:ppu-execute #:ppu-decode
    #:ppu-step #:ppu-run #:ppu-assemble #:ppu-load-program))
