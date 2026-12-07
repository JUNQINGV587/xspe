;;;; vkstate.lisp - the Vulkan presenter state struct and scratch objects.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :present)

(define-present-state
  (layout 0 :type u64)
  (vs 0 :type u64)
  (fs 0 :type u64)
  ;; the masked clear's fragment shaders by the rendering's attachments (2..4; 1 is FS), made at first use
  (cfs (make-array 5 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (5))))

(declaim (type present *present*) (type vk-arena *present-arena*) (type gfx *present-gfx*))
(defvar *present* (make-present))
(defvar *present-arena* (make-vk-arena))
(defvar *present-gfx* (make-gfx))       ; scratch: the state a rendering or a pipeline is made from
(defvar *present-clear-gfx* (make-gfx)) ; scratch: the masked clear's pipeline state
