;;;; package.lisp - the SYS.ORBIS package: what the PS4 and the PS5 share.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The Orbis OS family (src/sys/orbis/README.md): SELF and ELF loading with
;;;; the PS4/PS5 extensions, PRX modules and NIDs, and the kernel HLE both
;;;; machines have. A machine's differences are its params.lisp
;;;; (XSPE_ORBIS_PARAMS), loaded after this file.

(defpackage :sys.orbis
  (:use :cl :core :lib)
  (:export
    ;; the machine's parameters (params.lisp)
    #:+self-magic+ #:+self-version+ #:+thunk-base+ #:+thunk-size+ #:+module-base+ #:+module-end+
    #:+kmem-base+ #:+kmem-end+ #:+stack-base+ #:+stack-end+ #:+tcb-base+ #:+tcb-end+
    #:+direct-memory-size+))
