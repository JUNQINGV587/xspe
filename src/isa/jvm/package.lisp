;;;; package.lisp - the ISA.JVM package: Java Virtual Machine bytecode as a guest; its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.jvm
  (:use :cl :core)
  (:export
    ;; the opcode table (optab.lisp)
    #:jvm-optab #:jvm-wide-optab #:jvm-op #:jvm-op-opcode #:jvm-op-mnemonic #:jvm-op-operands
    #:jvm-op-pops #:jvm-op-pushes #:jvm-op-wide #:jvm-op-name #:jvm-op-length #:jvm-reserved-opcodes
    #:jvm-slot-count #:jvm-stack-effect
    ;; the models (model.lisp)
    #:jvm-models #:jvm-model-isa #:jvm-model-prop #:with-jvm-model))
