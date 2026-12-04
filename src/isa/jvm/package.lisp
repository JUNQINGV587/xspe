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
    #:jvm-models #:jvm-model-isa #:jvm-model-prop #:with-jvm-model
    ;; the state and the object model (state.lisp), for a runtime
    #:jvm #:make-jvm #:jvm-slots #:jvm-lp #:jvm-sp #:jvm-fl #:jvm-depth #:jvm-pc #:jvm-npc #:jvm-cb #:jvm-cp
    #:jvm-mth #:jvm-heap #:jvm-hend #:jvm-tid #:jvm-xcls #:jvm-pcls #:jvm-exc #:jvm-xarg #:jvm-halt
    #:+halt-run+ #:+halt-return+ #:+halt-uncaught+ #:+exc-none+ #:+exc-illegal+ #:+exc-null+ #:+exc-bound+
    #:+exc-arith+ #:+exc-negsize+ #:+exc-store+ #:+exc-cast+ #:+exc-monitor+ #:+exc-oom+ #:+exc-overflow+
    #:+exc-abstract+ #:+exc-incompat+ #:+exc-instantiation+ #:+exc-throw+ #:+exc-unresolved+ #:+exc-native+ #:+exc-block+
    #:+exc-refused+ #:+refuse-no-heap+ #:+refuse-ldc-kind+ #:+refuse-no-class+ #:+refuse-no-mirror+ #:+obj-klass+
    #:+obj-owner+ #:+obj-count+ #:+obj-length+ #:+obj-header+ #:+class-super+ #:+class-rcp+ #:+class-size+
    #:+class-vtable+ #:+class-nvtable+ #:+class-flags+ #:+class-elem+ #:+class-supers+ #:+class-nsupers+ #:+class-itable+
    #:+class-nitable+ #:+class-mirror+ #:+class-arrayof+ #:+class-record+ #:+method-code+ #:+method-locals+
    #:+method-stack+ #:+method-args+ #:+method-flags+ #:+method-class+ #:+method-index+ #:+method-xtab+ #:+method-nxtab+
    #:+method-ret+ #:+method-native+ #:+method-record+ #:+field-where+ #:+field-kind+ #:+field-class+ #:+field-record+
    #:+acc-static+ #:+acc-synchronized+ #:+acc-super+ #:+acc-native+ #:+acc-interface+ #:+acc-abstract+
    #:+class-array-root+ #:+ret-void+ #:+ret-int+ #:+ret-wide+ #:+ret-boolean+ #:+ret-byte+ #:+ret-char+ #:+ret-short+
    #:+ret-one+ #:+link-pc+ #:+link-lp+ #:+link-fl+ #:+link-cb+ #:+link-cp+ #:+link-mth+ #:+link-lock+ #:+link-slots+
    #:+cp-utf8+ #:+cp-integer+ #:+cp-float+ #:+cp-long+ #:+cp-double+ #:+cp-class+ #:+cp-string+ #:+cp-fieldref+
    #:+cp-methodref+ #:+cp-imethodref+ #:+cp-nametype+ #:+cp-mhandle+ #:+cp-mtype+ #:+cp-dynamic+ #:+cp-indy+
    #:+cp-module+ #:+cp-package+ #:+t-boolean+ #:+t-char+ #:+t-float+ #:+t-double+ #:+t-byte+ #:+t-short+ #:+t-int+
    #:+t-long+
    ;; a model's run loop (exec.lisp)
    #:jvm-run
    ;; the assembler (asm.lisp)
    #:jvm-assemble #:jvm-class-bytes))
