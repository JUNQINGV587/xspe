;;;; mtlstate.lisp - the Metal 4 presenter state struct and scratch objects.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :present)

(defmacro present-ds-states () 256)

(define-present-state
  (queue 0 :type u64)
  (residency-set 0 :type u64)
  (arg-table 0 :type u64)
  (vs-lib 0 :type u64)
  (fs-lib 0 :type u64)
  (vs-fn 0 :type u64)
  (fs-fn 0 :type u64)
  (vs-len 0 :type u32)
  (fs-len 0 :type u32)
  ;; masked-clear fragment shaders by attachment count (2..4; 1 uses fs-lib / fs-fn)
  (cfs-lib (make-array 5 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (5)))
  (cfs-fn (make-array 5 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (5)))
  (enc 0 :type u64)
  ;; third-frame retirement ring for triple-buffered Metal 4 frames in flight
  (pipe-retired-2 (make-array 1024 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (1024)))
  (pipe-retired-2-count 0 :type u32)
  ;; depth-stencil state cache (Metal separates MTLDepthStencilState from PSO)
  (ds-key (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (256)))
  (ds-handle (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (256)))
  (ds-count 0 :type u32)
  (ds-next 0 :type u32)
  (depth-stencil 0 :type u64)
  (depth-clip 0 :type u1))

(declaim (type present *present*) (type mtl-arena *present-arena*) (type gfx *present-gfx*))
(defvar *present* (make-present))
(defvar *present-arena* (make-mtl-arena))
(defvar *present-gfx* (make-gfx))
(defvar *present-clear-gfx* (make-gfx))
