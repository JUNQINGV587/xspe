;;;; package.lisp - the ISA.GBSM83 package: the Game Boy's CPU (the GBSM83 core of the LR35902), its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.gbsm83
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:gbsm83 #:make-gbsm83 #:gbsm83-p #:copy-gbsm83
    #:gbsm83-a #:gbsm83-f #:gbsm83-b #:gbsm83-c #:gbsm83-d #:gbsm83-e #:gbsm83-h #:gbsm83-l #:gbsm83-sp #:gbsm83-pc #:gbsm83-npc
    #:gbsm83-ime #:gbsm83-eidelay #:gbsm83-halt #:gbsm83-haltbug #:gbsm83-locked #:gbsm83-cycles #:gbsm83-exc #:gbsm83-refused
    ;; the machine's side: the bus, the interrupt lines and STOP (bus.lisp), reset (exec.lisp)
    #:gbsm83-bus-read8 #:gbsm83-bus-write8 #:gbsm83-bus-idle #:gbsm83-irq-pending #:gbsm83-irq-ack #:gbsm83-stop #:gbsm83-reset
    ;; the table (defgbsm83.lisp, gen/opcodes.lisp)
    #:defgbsm83op #:defgbsm83cb #:gbsm83-entries #:gbsm83-cb-entries
    ;; the guest role (exec.lisp)
    #:gbsm83-execute #:gbsm83cb-execute #:gbsm83-decode #:gbsm83-step #:gbsm83-run))
