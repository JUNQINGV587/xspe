;;;; package.lisp - the SYS.N64.GFX package: the RSP's graphics microcode, high-level emulated.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.n64.gfx
  (:use :cl :core :lib :isa.mips :isa.rdp :sys.n64)
  (:export
    #:*gfx-tasks* #:*gfx-lle-tasks* #:*gfx-check-same* #:*gfx-check-diff*))
