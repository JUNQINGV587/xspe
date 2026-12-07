;;;; package.lisp - the ISA.AVM1 package: ActionScript 1/2 bytecode as a guest; its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.avm1
  (:use :cl :core)
  (:export
    ;; the opcode table (optab.lisp)
    #:avm1-optab #:avm1-op #:avm1-op-opcode #:avm1-op-mnemonic #:avm1-op-version
    #:avm1-op-by-code #:avm1-op-by-name
    ;; the state and object model (state.lisp)
    #:avm1 #:make-avm1 #:avm1-state-p
    #:avm1-tags #:avm1-vals #:avm1-rtags #:avm1-rvals
    #:avm1-sp #:avm1-depth #:avm1-pc #:avm1-npc #:avm1-cb #:avm1-cend
    #:avm1-cp #:avm1-cplen #:avm1-globals #:avm1-swfver
    #:avm1-heap #:avm1-hend #:avm1-exc #:avm1-xarg #:avm1-halt
    #:+halt-run+ #:+halt-return+ #:+halt-end+
    #:+exc-none+ #:+exc-illegal+ #:+exc-unresolved+ #:+exc-native+ #:+exc-throw+ #:+exc-refused+
    #:+t-undef+ #:+t-null+ #:+t-bool+ #:+t-num+ #:+t-str+ #:+t-obj+ #:+t-arr+ #:+t-fn+ #:+t-int+
    #:+nat-trace+ #:+nat-timeline+ #:+nat-prop+ #:+nat-time+ #:+nat-url+ #:+nat-sprite+
    #:+str-len+ #:+str-data+ #:+str-header+
    #:+obj-proto+ #:+obj-count+ #:+obj-cap+ #:+obj-entries+ #:+obj-header+
    #:+ent-key+ #:+ent-tag+ #:+ent-val+ #:+ent-size+
    #:+fn-code+ #:+fn-len+ #:+fn-flags+ #:+fn-nargs+ #:+fn-nregs+ #:+fn-params+ #:+fn-header+
    #:avm1-alloc #:avm1-make-str #:avm1-make-obj #:avm1-obj-get #:avm1-obj-set #:avm1-str-eq
    #:*avm1-res-tag* #:*avm1-res-val*
    #:avm1-to-f64 #:avm1-to-i32 #:avm1-to-u32 #:avm1-to-bool
    ;; step and run loop (exec.lisp)
    #:avm1-insn-length #:avm1-decode #:avm1-execute #:avm1-step #:avm1-run
    ;; assembler (asm.lisp)
    #:avm1-assemble #:avm1-swf-bytes))
