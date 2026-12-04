;;;; package.lisp - the DEV package: the baseline every modelled device derives from.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :dev
  (:use :cl :core :lib)
  (:export
    #:+dev-words+ #:dev #:make-dev #:dev-regs #:dev-irq #:dev-refused #:dev-p
    #:dev-reg #:dev-merge #:dev-read #:dev-write #:dev-store #:dev-w1c #:dev-set-bits #:dev-clear-bits
    #:dev-reset #:dev-refuse #:dev-lane-mask #:dev-lane-shift #:dev-lane-value
    #:dev-dma-read8 #:dev-dma-read32 #:dev-dma-write8 #:dev-dma-write32 #:dev-dma-to-flat #:dev-dma-from-flat
    #:dev-bswap32))
