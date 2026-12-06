;;;; package.lisp - the ISA.SM83 package: the Game Boy's CPU (the SM83 core of the LR35902), its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.sm83
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:sm83 #:make-sm83 #:sm83-p #:copy-sm83
    #:sm83-a #:sm83-f #:sm83-b #:sm83-c #:sm83-d #:sm83-e #:sm83-h #:sm83-l #:sm83-sp #:sm83-pc #:sm83-npc
    #:sm83-ime #:sm83-eidelay #:sm83-halt #:sm83-haltbug #:sm83-locked #:sm83-cycles #:sm83-exc #:sm83-refused
    ;; the machine's side: the bus, the interrupt lines and STOP (bus.lisp), reset (exec.lisp)
    #:sm83-bus-read8 #:sm83-bus-write8 #:sm83-bus-idle #:sm83-irq-pending #:sm83-irq-ack #:sm83-stop #:sm83-reset
    ;; the table (defsm83.lisp, gen/opcodes.lisp)
    #:defsm83op #:defsm83cb #:sm83-entries #:sm83-cb-entries
    ;; the guest role (exec.lisp)
    #:sm83-execute #:sm83cb-execute #:sm83-decode #:sm83-step #:sm83-run))
