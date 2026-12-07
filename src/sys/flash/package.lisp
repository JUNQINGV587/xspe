;;;; package.lisp - the SYS.FLASH package: Flash Player runtime around AVM1 and AVM2.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.flash
  (:use :cl :core :lib)
  (:export
    ;; loader and runtime (link.lisp, rt.lisp)
    #:rt-load #:rt-start #:rt-slice #:rt-going-p #:rt-run #:rt-report
    #:*rt-vm* #:*rt-stop* #:*rt-arg* #:*rt-swf-bytes* #:*rt-avm1* #:*rt-avm2*
    #:+vm-none+ #:+vm-avm1+ #:+vm-avm2+
    #:+rt-ok+ #:+rt-format+ #:+rt-unsupported+ #:+rt-no-code+
    #:+rt-no-global+ #:+rt-no-method+ #:+rt-no-prop+ #:+rt-no-class+
    #:+rt-no-api+ #:+rt-refused+ #:+rt-illegal+ #:+rt-pending+ #:+rt-no-heap+ #:+rt-budget+
    #:+rt-swf+ #:+rt-swf-room+))
