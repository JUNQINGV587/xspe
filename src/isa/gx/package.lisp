;;;; package.lisp - the ISA.GX package: the GameCube's graphics processor (command stream, TEV, EFB) as an ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.gx
  (:use :cl :core)
  (:export
    ;; the machine (state.lisp)
    #:flipper #:make-flipper #:flipper-p #:gx-reset
    #:fl-cp #:fl-xf #:fl-xr #:fl-bp #:fl-color #:fl-depth
    #:fl-finish #:fl-token #:fl-token-int #:fl-commands #:fl-draws #:fl-triangles #:fl-pixels #:fl-copies
    #:+efb-width+ #:+efb-height+
    #:gx-gap-count #:+gap-opcode+ #:+gap-lighting+ #:+gap-primitive+ #:+gap-clip+ #:+gap-indirect+
    #:+gap-fog+ #:+gap-format+ #:+gap-copy+ #:+gap-memory+ #:+gap-call+
    ;; the FIFO (cmd.lisp)
    #:gx-fifo-push #:gx-fifo-byte #:gx-call
    ;; the EFB as the CPU reads and writes it (copy.lisp)
    #:gx-peek-color #:gx-peek-depth #:gx-poke-color #:gx-poke-depth))
