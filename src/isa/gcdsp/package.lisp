;;;; package.lisp - the ISA.GCDSP package: the GameCube DSP (also the Wii's and the Wii U's), its state contract.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.gcdsp
  (:use :cl :core)
  (:export
    ;; the state (state.lisp)
    #:gcdsp #:make-gcdsp #:gcdsp-p #:copy-gcdsp
    #:gcdsp-ar #:gcdsp-ix #:gcdsp-wr #:gcdsp-st #:gcdsp-sn #:gcdsp-ac #:gcdsp-ax
    #:gcdsp-prodl #:gcdsp-prodm1 #:gcdsp-prodh #:gcdsp-prodm2 #:gcdsp-sr #:gcdsp-cr
    #:gcdsp-pc #:gcdsp-npc #:gcdsp-ints #:gcdsp-halt #:gcdsp-exc #:gcdsp-refused #:gcdsp-faddr
    #:gcdsp-iram #:gcdsp-irom #:gcdsp-dram #:gcdsp-coef
    #:+refused-undescribed+ #:+refused-unmapped-fetch+ #:+refused-unmapped-read+ #:+refused-unmapped-write+
    #:+refused-stack+ #:+refused-ifx+
    ;; the machine's side: memory and the hardware registers (state.lisp), requests (exec.lisp)
    #:gcdsp-imem-read #:gcdsp-dmem-read #:gcdsp-dmem-write #:gcdsp-ifx-read #:gcdsp-ifx-write
    #:gcdsp-request #:gcdsp-reset
    ;; the encodings (defgcdsp.lisp, gen/opcodes.lisp)
    #:defgcdspenc #:defgcdspext #:gcdsp-encodings #:gcdsp-ext-encodings
    ;; the guest role (exec.lisp)
    #:gcdsp-execute #:gcdsp-decode #:gcdspx-execute #:gcdspx-decode #:gcdsp-step #:gcdsp-run))
