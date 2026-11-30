;;;; package.lisp - the PRESENT package: RSX frames to Vulkan, shown in a window or offscreen.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :present
  (:use :cl :core :isa.rsx :isa.vk)
  (:export
    ;; the presenter (frame.lisp): open it, then RSX events become Vulkan commands
    #:*present* #:present-open #:present-close #:present-poll
    #:pr-frames #:pr-draws #:pr-clears #:pr-skipped #:pr-open
    ;; the device layer (hosts.lisp)
    #:host-vkp-pixel #:host-vkp-dump #:*present-trace*))
