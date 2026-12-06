;;;; package.lisp - the ISA.NV2A package: the Xbox's GPU (NVIDIA NV2A, Kelvin), described as an ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.nv2a
  (:use :cl :core)
  (:export
    ;; the bus contract (README.md)
    #:nv2a #:make-nv2a #:nv2a-reset #:nv2a-mmio-read #:nv2a-mmio-write #:nv2a-pusher-step #:nv2a-irq
    #:nv2a-vblank #:nv2a-ram-read32 #:nv2a-ram-write32 #:nv2a-ram-size #:nv2a-event
    #:+nv2a-event-clear+ #:+nv2a-event-draw+ #:+nv2a-event-flip+))
