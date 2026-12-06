;;;; sgpkg.lisp - the PRESENT package of a build whose GPU host is the Vita's SGX (XSPE_GPU=sgx).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The same presenter interface as package.lisp's on Vulkan and vdpkg.lisp's on the Voodoo, for the
;;;; machines and the run layer: open, poll, close, pictures, shots, a rasterizer's memory. Its draws
;;;; are SceGxm calls the planner finds (src/isa/gxm/plan.lisp) and USSE programs the matcher covers
;;;; (src/isel/usse.lisp); the platform's SceGxm runs them (src/isa/gxm/host.lisp: a Vita's, or the
;;;; reference SGX here, src/isa/gxm/ref.lisp).

(defpackage :present
  (:use :cl :core :isa.gxm)
  (:export
    ;; the presenter (sgframe.lisp)
    #:present-open #:present-close #:present-poll #:present-video-mode
    ;; pictures a machine makes itself
    #:present-picture #:present-picture-put #:present-picture-guest #:present-show #:present-show-black
    #:present-shot
    ;; a rasterizer's primitives, drawn by the SGX (sgraster.lisp)
    #:present-raster-open #:present-raster-draw #:present-raster-upload-begin #:present-raster-upload
    #:present-raster-put16 #:present-raster-get #:present-raster-show #:present-raster-read
    #:present-raster-want-x #:present-raster-want-y #:present-raster-want-w #:present-raster-want-h
    ;; the platform's screen (vdhosts.lisp)
    #:host-scr-open #:host-scr-put #:host-scr-show #:host-scr-poll #:host-scr-dump #:host-scr-close
    ;; what the run layer's title reads (vdhosts.lisp)
    #:host-vkp-title #:host-vkp-title-fact #:*present* #:pr-open #:pr-frames))
