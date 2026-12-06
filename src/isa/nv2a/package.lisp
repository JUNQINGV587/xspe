;;;; package.lisp - the ISA.NV2A package: the Xbox's GPU (NVIDIA NV2A, Kelvin), described as an ISA.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :isa.nv2a
  (:use :cl :core)
  (:export
    ;; the bus contract (README.md)
    #:nv2a #:make-nv2a #:nv2a-reset #:nv2a-mmio-read #:nv2a-mmio-write #:nv2a-pusher-step #:nv2a-irq
    #:nv2a-vblank #:nv2a-ram-read32 #:nv2a-ram-write32 #:nv2a-ram-size #:nv2a-event
    #:+nv2a-event-clear+ #:+nv2a-event-draw+ #:+nv2a-event-flip+ #:nv2a-clock-ns
    ;; the machine's parts and counts
    #:nv2a-gfx #:nv2a-regs #:nv2a-ramin #:nv2a-kelvin #:nv2a-program #:nv2a-constants #:nv2a-inline
    #:nv2a-inline-count #:nv2a-words #:nv2a-methods #:nv2a-draws #:nv2a-clears #:nv2a-flips #:nv2a-refused
    ;; the Kelvin class
    #:defmethod-kel #:kreg #:kelvin-method #:kel-sem-body #:kel-writes #:*kel-methods* #:nv2a-assemble))
