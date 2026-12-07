;;;; vkstate.lisp - the Vulkan presenter state struct and scratch objects.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :present)

(defmacro present-targets () 128)
(defmacro present-pipelines () 1024)
(defmacro present-max-images () 2049)

(defstruct (present (:conc-name pr-))
  (open 0 :type u1)
  (quit 0 :type u1)                     ; the window was asked to close
  (device 0 :type u64)
  (layout 0 :type u64)
  (vs 0 :type u64)
  (fs 0 :type u64)
  ;; the masked clear's fragment shaders by the rendering's attachments (2..4; 1 is FS), made at first use
  (cfs (make-array 5 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (5)))
  ;; the upload space (present.c): chunks of UPLOAD-CHUNK bytes, each its own buffer; a range used
  ;; lies in one chunk. UPLOAD-SIZE is the end of the chunk being filled, UPLOAD-BUFFER its buffer
  (upload-buffers (make-array 8 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (8)))
  (upload-chunk 0 :type u32)
  (upload-total 0 :type u32)
  (upload-limit 0 :type u32)            ; end of the active frame slot's half of the upload space
  (upload-buffer 0 :type u64)
  (upload-size 0 :type u32)
  (upload 0 :type u32)                  ; the next free byte of the upload space in this frame
  (in-flight 1 :type u8)                ; 2 in a window (double-buffered upload & command buffers), 1 headless
  (slot 0 :type u8)                     ; active frame-in-flight slot (0 or 1)
  (cb 0 :type u64)                      ; the frame's command buffer, 0 between frames
  ;; the rendering open in the frame
  (pass-open 0 :type u1)
  (pass-count 0 :type u8)
  (pass-color (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (pass-depth 0 :type u32)
  (pass-width 0 :type u32)
  (pass-height 0 :type u32)
  (pass-read 0 :type u1)                ; its colour target 0 is read in place by its draws (GENERAL)
  (want-read 0 :type u1)                ; the next draw reads its pixel's colour (present-pass)
  (want-color (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  ;; render targets: guest surface -> image
  (target-address (make-array 128 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (128)))
  (target-width (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (target-height (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (target-format (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (target-image (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (target-count 0 :type u32)
  (target-next 0 :type u32)             ; the slot to replace when the cache is full
  ;; pipelines: key -> handle
  (pipe-key (make-array 1024 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (1024)))
  (pipe-handle (make-array 1024 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (1024)))
  (pipe-count 0 :type u32)
  (pipe-next 0 :type u32)
  ;; pipelines put out of the cache: with 2 frames in flight, retired pipelines wait one extra frame
  ;; (pipe-retired -> pipe-retired-prev -> destroyed) so the previous GPU frame is done with them
  (pipe-retired (make-array 1024 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (1024)))
  (pipe-retired-count 0 :type u32)
  (pipe-retired-prev (make-array 1024 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (1024)))
  (pipe-retired-prev-count 0 :type u32)
  (pipeline 0 :type u64)                ; bound in this frame
  ;; the picture a machine made itself (picture.lisp)
  (pic-image 0 :type u32) (pic-width 0 :type u32) (pic-height 0 :type u32)
  ;; images used as attachments that were since sampled (render to texture), by 1-based image number
  (sampled (make-array 2049 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (2049)))
  ;; counters
  (frames 0 :type u32)
  (uploads 0 :type u32)                 ; the upload space begun again (each frame, after a flush): older offsets are gone
  ;; the console's output mode (PRESENT-VIDEO-MODE): its picture's aspect, 0 0 for none (the picture fills the
  ;; shown image), and the place last given to the device layer (PRESENT-PLACE), x | y << 16 | w << 32 | h << 48
  (aspect-w 0 :type u32) (aspect-h 0 :type u32) (place 0 :type u64)
  (draws 0 :type u32)
  (clears 0 :type u32)
  (skipped 0 :type u32)
  ;; render targets not made for want of a Vulkan format: their surface formats (said once each)
  (no-format-codes (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (no-format-said 0 :type u8)
  (no-format 0 :type u32)
  (skip-why (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8))))

(declaim (type present *present*) (type vk-arena *present-arena*) (type gfx *present-gfx*))
(defvar *present* (make-present))
(defvar *present-arena* (make-vk-arena))
(defvar *present-gfx* (make-gfx))       ; scratch: the state a rendering or a pipeline is made from
(defvar *present-clear-gfx* (make-gfx)) ; scratch: the masked clear's pipeline state
