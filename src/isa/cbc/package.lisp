;;;; package.lisp - the ISA.CBC package: the C bitcode, what tools/xcc lowers C to; exports its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.cbc
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:cbc #:make-cbc #:cbc-p #:copy-cbc #:cbc-r #:cbc-pc #:cbc-npc #:cbc-exc
    #:+exc-none+ #:+exc-illegal+ #:+exc-divide+ #:+exc-halt+
    #:+reg-sp+ #:+reg-lr+ #:+reg-fp+ #:+reg-tp+
    ;; the guest role (exec.lisp, asm.lisp)
    #:cbc-execute #:cbc-decode #:cbc-step #:cbc-step-leaves #:cbc-run #:cbc-fetch
    #:cbc-assemble #:cbc-load-program
    ;; code outside an instruction (loaders: src/sys/cbc), and where a program's arguments are (sys.lisp)
    #:cbc-load #:cbc-store #:*cbc-arg-name* #:*cbc-arg-rest* #:+cbc-arg-self+
    ;; each atomic instruction's memory order (atomic.lisp)
    #:+cbc-orders+))
