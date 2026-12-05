;;;; package.lisp - the DEV.FB package: a scanout, the surface a display engine shows.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :dev.fb
  (:use :cl :core :lib :dev)
  (:export
    #:+fb-argb8888+ #:+fb-abgr8888+ #:+fb-rgb565+ #:fb #:make-fb #:fb-addr #:fb-width #:fb-height
    #:fb-pa #:fb-mapped #:fb-page0 #:fb-pages #:+fb-map-pages+
    #:fb-stride #:fb-format #:fb-enabled #:fb-frames #:fb-bpp #:fb-rgba #:fb-shown-p #:fb-copy-rgba #:fb-hash))
