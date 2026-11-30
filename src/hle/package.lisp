;;;; package.lisp - the LPS3.HLE package: the HLE firmware: LV2 syscalls and the sce libraries.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.hle
  (:use :cl :lps3 :lps3.ppu :lps3.rsx)
  (:export
    #:defhle #:defhle-todo #:deflv2 #:deflv2-todo #:call-hle #:call-lv2 #:hle-call #:hle-call-index
    #:nid #:hle-module #:hle-index #:hle-trap-word #:hle-trap-index
    ;; what the loader binds and boots with
    #:hle-resolve #:hle-find-module #:hle-install-thunks #:hle-bind-unknown
    #:hle-opd-address #:hle-thunk-address #:hle-reset #:hle-init-main-thread
    #:arena-alloc #:*stack-arena* #:*hle-stop*
    #:define-guest-struct #:guest-ref #:guest-set #:guest-offset #:guest-sizeof
    ;; the RSX's driver (gcmsys.lisp): what the scheduler calls
    #:*gcm-rsx* #:gcm-service #:gcm-vblank #:gcm-next-handler #:*gcm-handler-arg* #:*gcm-trace*))
