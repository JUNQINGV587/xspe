;;;; hosts.lisp - the device layer the presenter needs beyond Vulkan commands (resolute vulkan).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The instance, the device, images, the upload buffer, frames and showing
;;;; one: tools/ctil/resolute/vulkan/present.c. Handles are u64, image
;;;; numbers u32 (1-based, 0 none). The reference bodies stand for a device
;;;; that records nothing: fixed handles, counted images, pixels 0; with
;;;; *PRESENT-TRACE* they print each call, next to the Vulkan trace
;;;; (*VK-TRACE*, src/target/vk/host.lisp).

(in-package :lps3.present)

(defvar *present-trace* nil "print each reference call of the device layer")
(defvar *ref-images* 0)

(defun present-ref-trace (name &rest args)
  (when *present-trace*
    (format t "vkp ~A~{ ~D~}~%" name args)))

;; MODE 0: a window when a display is there (and the build has SDL3), else
;; offscreen; 1: a window; 2: offscreen. -> 0, or a negative error
(defhost host-vkp-open ((width u32) (height u32) (mode u32)) s32
  (setq *ref-images* 0)
  (present-ref-trace "open" width height mode)
  0)

(defhost host-vkp-close () nil
  (present-ref-trace "close")
  nil)

(defhost host-vkp-device () u64 #xDE71CE)
(defhost host-vkp-pipeline-layout () u64 #x1A70)

;; the window's events -> 1 once it was asked to close
(defhost host-vkp-poll () s32 0)

;; a render target image of FORMAT (a VkFormat: colour or depth), in its
;; attachment layout -> its number, 0 on failure
(defhost host-vkp-image ((width u32) (height u32) (format u32)) u32
  (setq *ref-images* (+ *ref-images* 1))
  (present-ref-trace "image" width height format)
  *ref-images*)

(defhost host-vkp-image-view ((image u32)) u64
  (+ #xA000 image))

;; the host-visible buffer vertex and index data are copied into
(defhost host-vkp-upload-buffer () u64 #xB0F)
(defhost host-vkp-upload-size () u32 #x1000000)
(defhost host-vkp-put8 ((offset u32) (value u32)) nil nil)
(defhost host-vkp-put16 ((offset u32) (value u32)) nil nil)
(defhost host-vkp-put32 ((offset u32) (value u32)) nil nil)

;; the frame's command buffer, recording (waits for the last frame first)
(defhost host-vkp-frame-begin () u64
  (present-ref-trace "frame-begin")
  #xC0FFEE)

;; a full memory barrier between two renderings in the frame
(defhost host-vkp-pass-barrier () nil
  (present-ref-trace "pass-barrier")
  nil)

;; end the frame and show IMAGE (0: black): submit, present or read back
(defhost host-vkp-frame-end ((image u32)) s32
  (present-ref-trace "frame-end" image)
  0)

;; the shown frame, offscreen: pixel (x, y) as R G B A from the top byte
(defhost host-vkp-pixel ((x u32) (y u32)) u32 0)

;; the shown frame, offscreen, as a binary PPM
(defhost host-vkp-dump ((path string)) s32
  (present-ref-trace "dump")
  0)
