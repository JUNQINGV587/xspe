;;;; package.lisp - the LPS3.LOADER package: from a disc image or file to a PPU ready to run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lps3.loader
  (:use :cl :lps3 :lps3.ppu :lps3.hle)
  ;; HLE internals the loader binds imports and sets up the main thread with
  ;; (src/hle/README.md, "Binding imports"); not exported by LPS3.HLE yet
  (:import-from :lps3.hle
    #:hle-resolve #:hle-find-module #:hle-install-thunks #:hle-bind-unknown
    #:hle-opd-address #:hle-thunk-address #:hle-reset #:hle-init-main-thread
    #:arena-alloc #:*stack-arena* #:*hle-stop*
    #:define-guest-struct #:guest-ref #:guest-set #:guest-offset #:guest-sizeof)
  (:export
    #:ldr-boot #:ldr-boot-arg #:ldr-run #:ldr-load-file #:ldr-load-elf
    #:self-to-elf #:iso-open #:iso-lookup #:psf-find
    #:aes-set-key #:aes-set-iv #:aes-cbc-decrypt #:aes-cbc-encrypt #:aes-ctr
    #:aes-ecb-decrypt #:aes-ecb-encrypt #:inflate #:zlib-inflate))
