;;;; state.lisp - the PS Vita GPU's state as its driver sets it: the scene's surfaces, the programs, the draw state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SGX543MP4+ is driven by command streams that the console's driver
;;;; (the firmware's SceGxm) writes and nothing public describes. The state
;;;; here is what those streams set, in the units of the SceGxm interface:
;;;; a scene's render target, colour surface and depth/stencil surface;
;;;; each draw's programs (GXPs: gxp.lisp), vertex streams and attributes,
;;;; textures (their control words: texture.lisp), uniform buffers, and the
;;;; fixed-function state (cull, depth, stencil, polygon modes, region clip,
;;;; viewport, blending). The machine's driver (the HLE's SceGxm,
;;;; src/sys/vita/hle/gxm.lisp; in lle mode the firmware's own, once its
;;;; streams are described) writes it and calls GXM-EVENT at each scene's
;;;; begin and end and each draw; GXM-DERIVE (derive.lisp) makes the abstract
;;;; graphics state of a draw from it. Nothing here depends on the HLE.
;;;;
;;;; The values are SceGxm's [VITAHEADERS psp2/gxm.h]: a depth function as
;;;; SceGxmDepthFunc (bits 22..24), a stencil function as SceGxmStencilFunc
;;;; (bits 25..27), a write mode as SceGxmDepthWriteMode (0 enabled),
;;;; SceGxmCullMode, SceGxmPolygonMode, SceGxmRegionClipMode, SceGxmPrimitiveType
;;;; (bits 26..28), SceGxmIndexFormat, a fragment program's SceGxmBlendInfo as
;;;; its 32-bit word (the colour mask bits 0..3: A R G B; the colour and alpha
;;;; functions bits 8..11 and 12..15; the colour source and destination
;;;; factors 16..19 and 20..23, the alpha's 24..27 and 28..31) [SCARLETNX
;;;; src/vita/gpu/gxm.h].

(in-package :isa.gxm)

(defconstant +gxm-event-draw+ 1)
(defconstant +gxm-event-scene-begin+ 2)
(defconstant +gxm-event-scene-end+ 3)

(defstruct (sgx (:conc-name sgx-))
  (gfx (make-gfx) :type gfx)
  ;; the scene: the render target's size and samples (SceGxmMultisampleMode 0, 1 2x, 2 4x)
  (in-scene 0 :type u1)
  (target-width 0 :type u32) (target-height 0 :type u32) (target-msaa 0 :type u32)
  ;; the colour surface (0 data: none): data, stride in pixels, width, height, SceGxmColorFormat,
  ;; SceGxmColorSurfaceType, scale mode (1 MSAA downscale), gamma, output register size
  (color-data 0 :type u32) (color-stride 0 :type u32) (color-width 0 :type u32) (color-height 0 :type u32)
  (color-format 0 :type u32) (color-type 0 :type u32) (color-scale 0 :type u32) (color-gamma 0 :type u32)
  ;; the depth/stencil surface (0 format: none): SceGxmDepthStencilFormat, tiled, the stride in samples,
  ;; the depth and stencil data, the background depth (f32 bits) and stencil, force load and store
  (depth-format 0 :type u32) (depth-tiled 0 :type u32) (depth-stride 0 :type u32) (depth-data 0 :type u32)
  (stencil-data 0 :type u32) (depth-background #x3F800000 :type u32) (stencil-background 0 :type u32)
  (depth-load 0 :type u32) (depth-store 0 :type u32)
  ;; the programs: GXP addresses, and their state the shader patcher fixed
  (vertex-gxp 0 :type u32) (fragment-gxp 0 :type u32)
  (attr-count 0 :type u32)
  (attr-stream (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (attr-offset (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (attr-format (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (attr-components (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (attr-register (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (stream-count 0 :type u32)
  (stream-stride (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (stream-source (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (stream-address (make-array 16 :element-type 'u32 :initial-element 0) :type (simple-array u32 (16)))
  (blend-on 0 :type u1) (blend-info #xF :type u32) (output-format 0 :type u32) (fragment-msaa 0 :type u32)
  ;; textures: units 0..15 the fragment program's, 16..19 the vertex program's, 4 words each
  (tex (make-array 80 :element-type 'u32 :initial-element 0) :type (simple-array u32 (80)))
  ;; uniform buffers: 0..15 the vertex program's (14 the default one), 16..31 the fragment program's
  (uniform (make-array 32 :element-type 'u32 :initial-element 0) :type (simple-array u32 (32)))
  ;; the fixed function: front 0, back 1
  (cull 0 :type u32) (two-sided 0 :type u32)
  (polygon-mode (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (depth-func (make-array 2 :element-type 'u32 :initial-element #x01C00000) :type (simple-array u32 (2)))
  (depth-write (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (stencil-func (make-array 2 :element-type 'u32 :initial-element #x0E000000) :type (simple-array u32 (2)))
  (stencil-fail (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (stencil-zfail (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (stencil-pass (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (stencil-cmask (make-array 2 :element-type 'u32 :initial-element #xFF) :type (simple-array u32 (2)))
  (stencil-wmask (make-array 2 :element-type 'u32 :initial-element #xFF) :type (simple-array u32 (2)))
  (stencil-ref (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (fragment-enable (make-array 2 :element-type 'u32 :initial-element 0) :type (simple-array u32 (2)))
  (point-line-width (make-array 2 :element-type 'u32 :initial-element 1) :type (simple-array u32 (2)))
  (region-mode #x80000000 :type u32) (clip-x0 0 :type u32) (clip-y0 0 :type u32) (clip-x1 0 :type u32)
  (clip-y1 0 :type u32)
  (viewport-on 1 :type u1)
  (viewport (make-array 6 :element-type 'single-float :initial-element 0.0)  ; x offset, scale, y, z
   :type (simple-array single-float (6)))
  ;; the draw: SceGxmPrimitiveType, SceGxmIndexFormat, the indices' address, count, instances
  (primitive 0 :type u32) (index-format 0 :type u32) (indices 0 :type u32) (count 0 :type u32)
  (instances 1 :type u32)
  ;; counters
  (scenes 0 :type u64) (draws 0 :type u64))

(declaim (type sgx *sgx*))
(defvar *sgx* (make-sgx))

(defun gxm-reset (g)
  "the GPU's power-on state"
  (declare (type sgx g))
  (setf (sgx-in-scene g) 0 (sgx-cull g) 0 (sgx-two-sided g) 0 (sgx-region-mode g) #x80000000 (sgx-viewport-on g) 1
        (sgx-blend-on g) 0 (sgx-blend-info g) #xF (sgx-vertex-gxp g) 0 (sgx-fragment-gxp g) 0)
  (dotimes (i 2)
    (setf (aref (sgx-polygon-mode g) i) 0 (aref (sgx-depth-func g) i) #x01C00000 (aref (sgx-depth-write g) i) 0
          (aref (sgx-stencil-func g) i) #x0E000000 (aref (sgx-stencil-fail g) i) 0 (aref (sgx-stencil-zfail g) i) 0
          (aref (sgx-stencil-pass g) i) 0 (aref (sgx-stencil-cmask g) i) #xFF (aref (sgx-stencil-wmask g) i) #xFF
          (aref (sgx-stencil-ref g) i) 0 (aref (sgx-fragment-enable g) i) 0 (aref (sgx-point-line-width g) i) 1))
  (dotimes (i 16) (setf (aref (sgx-stream-address g) i) 0))
  (dotimes (i 32) (setf (aref (sgx-uniform g) i) 0))
  (dotimes (i 80) (setf (aref (sgx-tex g) i) 0))
  nil)

(declaim (notinline gxm-event))
(defun gxm-event (g kind)
  "a scene began or ended, or a draw is to be made (KIND +gxm-event-...+): the consumer (the
   machine's GPU, src/sys/vita/gpu.lisp) defines this again"
  (declare (type sgx g) (type u8 kind) (ignorable g kind))
  nil)
