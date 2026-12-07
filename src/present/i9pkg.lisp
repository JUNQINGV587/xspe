;;;; i9pkg.lisp - the PRESENT package of a build whose GPU host is an Intel GPU through the freebsd-drm host (XSPE_GPU=i915).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The same presenter interface as vdpkg.lisp's and sgpkg.lisp's, for the machines and the run layer:
;;;; open, poll, close, pictures, shots. The GPU's work is what a machine's pair gives it (i9frame.lisp:
;;;; fills of a buffer by a batch on the render engine, written back to guest memory); a flip's display
;;;; buffer is shown as a picture on the platform's screen (vdhosts.lisp).

(defpackage :present
  (:use :cl :core :isa.i915)
  (:export
    ;; the presenter (i9frame.lisp)
    #:present-open #:present-close #:present-poll #:present-video-mode
    ;; pictures a machine makes itself
    #:present-picture #:present-picture-put #:present-picture-guest #:present-show #:present-show-black
    #:present-show-drawn #:present-pair-summary
    #:present-shot
    ;; the GPU: a fill of guest memory, run on the device (i9frame.lisp)
    #:present-i9-gpu #:present-i9-fill-guest #:present-i9-status
    ;; the platform's screen (vdhosts.lisp)
    #:host-scr-open #:host-scr-put #:host-scr-show #:host-scr-poll #:host-scr-dump #:host-scr-close
    ;; what the run layer's title reads (vdhosts.lisp)
    #:host-vkp-title #:host-vkp-title-fact #:*present* #:pr-open #:pr-frames))
