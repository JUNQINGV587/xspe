;;;; package.lisp - the ISA.AVM2 package: ActionScript 3 (ABC) bytecode as a guest; its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.avm2
  (:use :cl :core :lib)
  (:export
    ;; the opcode table (optab.lisp)
    #:avm2-optab #:avm2-op #:avm2-op-opcode #:avm2-op-mnemonic #:avm2-op-ops
    #:avm2-op-by-code #:avm2-op-by-name
    ;; the state and object model (state.lisp)
    #:avm2 #:make-avm2 #:avm2-state-p
    #:avm2-tags #:avm2-vals #:avm2-stags #:avm2-svals
    #:avm2-lp #:avm2-sp #:avm2-sc #:avm2-fl #:avm2-depth
    #:avm2-pc #:avm2-npc #:avm2-cb #:avm2-cend #:avm2-abc #:avm2-mth #:avm2-globals
    #:avm2-heap #:avm2-hend #:avm2-exc #:avm2-xarg #:avm2-xtag #:avm2-xval #:avm2-halt
    #:+halt-run+ #:+halt-return+ #:+halt-uncaught+
    #:+exc-none+ #:+exc-illegal+ #:+exc-unresolved+ #:+exc-native+ #:+exc-throw+
    #:+exc-type-error+ #:+exc-ref-error+ #:+exc-range-error+ #:+exc-refused+
    #:+t-undef+ #:+t-null+ #:+t-bool+ #:+t-int+ #:+t-uint+ #:+t-num+
    #:+t-str+ #:+t-obj+ #:+t-arr+ #:+t-ns+ #:+t-cls+ #:+t-fn+
    #:+link-slots+
    #:+avm2-str-len+ #:+avm2-str-data+ #:+avm2-str-header+
    #:+avm2-obj-cls+ #:+avm2-obj-count+ #:+avm2-obj-cap+ #:+avm2-obj-ents+ #:+avm2-obj-slots+ #:+avm2-obj-header+
    #:+avm2-ent-key+ #:+avm2-ent-tag+ #:+avm2-ent-val+ #:+avm2-ent-size+
    #:+avm2-cls-inst+ #:+avm2-cls-cinit+ #:+avm2-cls-iinit+ #:+avm2-cls-super+ #:+avm2-cls-obj+ #:+avm2-cls-header+
    #:avm2-alloc #:avm2-make-str #:avm2-make-str-lit #:avm2-str-eq #:avm2-make-obj #:avm2-obj-get #:avm2-obj-set
    #:*avm2-res-tag* #:*avm2-res-val*
    #:avm2-to-f64 #:avm2-to-i32 #:avm2-to-u32 #:avm2-to-bool
    ;; step and run loop (exec.lisp)
    #:avm2-insn-length #:avm2-decode #:avm2-execute #:avm2-step #:avm2-run
    ;; assembler (asm.lisp)
    #:avm2-assemble #:avm2-abc-bytes #:avm2-swf-bytes))
