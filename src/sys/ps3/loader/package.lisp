;;;; package.lisp - the SYS.PS3.LOADER package: from a disc image or file to a PPU ready to run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :sys.ps3.loader
  (:use :cl :core :isa.ppc :sys.ps3.lv2)
  ;; HLE internals the loader binds imports and sets up the main thread with
  ;; (src/sys/ps3/lv2/README.md, "Binding imports"); not exported by SYS.PS3.LV2 yet
  (:export
    #:ldr-boot #:ldr-boot-arg #:ldr-run #:ldr-load-file #:ldr-load-elf
    #:self-to-elf #:iso-open #:iso-lookup #:psf-find
    #:aes-set-key #:aes-set-iv #:aes-cbc-decrypt #:aes-cbc-encrypt #:aes-ctr
    #:aes-ecb-decrypt #:aes-ecb-encrypt #:inflate #:zlib-inflate))
