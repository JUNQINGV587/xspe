;;;; package.lisp - the SYS.JVM package: the Java Virtual Machine around its instructions (src/isa/jvm), and its HLE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.jvm
  (:use :cl :core :lib :isa.jvm)
  (:export
    ;; loading and linking (link.lisp)
    #:rt-load #:rt-start #:*rt-stop* #:*rt-arg* #:*rt-class*
    #:+rt-ok+ #:+rt-format+ #:+rt-version+ #:+rt-no-class+ #:+rt-no-field+ #:+rt-no-method+
    #:+rt-array-class+ #:+rt-clinit+ #:+rt-cp-kind+ #:+rt-refused+ #:+rt-illegal+ #:+rt-pending+
    #:+rt-no-heap+ #:+rt-no-native+ #:+rt-no-main+ #:+rt-budget+
    ;; resolution, the natives' calls, the run (rt.lisp)
    #:rt-resolve #:rt-native #:rt-slice #:rt-going-p #:rt-run #:rt-report
    ;; guest memory (link.lisp)
    #:+rt-cf+ #:+rt-cf-room+))
