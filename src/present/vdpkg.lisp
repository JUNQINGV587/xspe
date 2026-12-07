;;;; vdpkg.lisp - the PRESENT package of a build whose GPU host is the 3dfx Voodoo (XSPE_GPU=voodoo).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The same presenter interface as package.lisp's on Vulkan, for the machines and the run layer:
;;;; open, poll, close, pictures, shots, a rasterizer's memory. Its operations are planned onto
;;;; the Voodoo (src/isa/voodoo: VD-OP-PLAN, VD-STATE-PLAN, the combine match of src/isel/vd.lisp)
;;;; and the build's CPU host, by their cost models (src/present/README.md, "On a Voodoo").

(defpackage :present
  (:use :cl :core :isa.voodoo)
  (:export
    ;; the presenter (vdframe.lisp)
    #:present-open #:present-close #:present-poll #:present-video-mode
    ;; pictures a machine makes itself
    #:present-picture #:present-picture-put #:present-picture-guest #:present-show #:present-show-black
    #:present-show-drawn #:present-pair-summary
    #:present-shot
    ;; a rasterizer's primitives, planned onto the card or the CPU (vdraster.lisp)
    #:present-raster-open #:present-raster-draw #:present-raster-upload-begin #:present-raster-upload
    #:present-raster-put16 #:present-raster-get #:present-raster-show #:present-raster-read
    #:present-raster-want-x #:present-raster-want-y #:present-raster-want-w #:present-raster-want-h
    ;; the platform's screen (vdhosts.lisp)
    #:host-scr-open #:host-scr-put #:host-scr-show #:host-scr-poll #:host-scr-dump #:host-scr-close
    ;; what the run layer's title reads (vdhosts.lisp)
    #:host-vkp-title #:host-vkp-title-fact #:*present* #:pr-open #:pr-frames))
