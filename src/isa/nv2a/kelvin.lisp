;;;; kelvin.lisp - the Kelvin class (NV097): its methods as effects on the abstract graphics state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The method addresses are [ENVYTOOLS]'s and [XEMU]'s (nv2a_regs.h); the
;;;; effects are [XEMU]'s (pgraph/pgraph.c, read for facts). The NV2A transforms
;;;; vertices to window coordinates in its vertex unit (the program or the fixed
;;;; path, both of which read the viewport's scale and offset from the transform
;;;; constants), so the abstract viewport is the colour surface's rectangle.
;;;;
;;;; Memory. A context DMA method names a DMA object in PRAMIN (its instance,
;;;; which the pusher translated through RAMHT): its first word has the class,
;;;; the target and the low 12 bits of the address (ADJUST, bits 20-31), its
;;;; second the limit, its third the page frame. The address is masked to the
;;;; 128 MiB of physical memory ([XEMU] nv2a.c nv_dma_load, nv_dma_map).
;;;;
;;;; Draws. BEGIN_END with a topology opens a draw; the methods between give its
;;;; vertices one of four ways, and BEGIN_END 0 ends it:
;;;;   DRAW_ARRAYS          ranges of the vertex arrays; contiguous ranges join ([XEMU])
;;;;   ARRAY_ELEMENT16/32   indices into the arrays, kept in INLINE (two 16-bit a word, low first)
;;;;   INLINE_ARRAY         the vertices' words, kept in INLINE
;;;;   the SET_VERTEX* and SET_*COLOR*/TEXCOORD* methods  one vertex at a time (immediate mode):
;;;;                        a vertex ends with the last component of attribute 0 (position)
;;;; Each ends as one GFX-DRAW (one for each joined range of DRAW_ARRAYS). Indices
;;;; and inline words are not in guest memory: a presenter reads them from INLINE
;;;; (the abstract index address is 0, its type uint32).

(in-package :isa.nv2a)

;;; ---- DMA objects ---------------------------------------------------------------------------------

(defun nv2a-dma-address (nv2a instance)
  "the physical address of the DMA object at INSTANCE (a byte offset in PRAMIN)"
  (declare (type nv2a nv2a) (type u32 instance))
  (let ((flags (ramin-read nv2a instance)) (frame (ramin-read nv2a (+ instance 8))))
    (logand (logior (logand frame #xFFFFF000) (ash flags -20)) #x07FFFFFF)))

(defun nv2a-dma-limit (nv2a instance)
  (declare (type nv2a nv2a) (type u32 instance))
  (ramin-read nv2a (+ instance 4)))

;;; ---- the object, the channel, flips, semaphores ----------------------------------------------------

(define-kel-registers
  (NV097_SET_OBJECT #x0000)
  (NV097_SET_CONTEXT_DMA_NOTIFIES #x0180) (NV097_SET_CONTEXT_DMA_A #x0184) (NV097_SET_CONTEXT_DMA_B #x0188)
  (NV097_SET_CONTEXT_DMA_STATE #x0190) (NV097_SET_CONTEXT_DMA_VERTEX_A #x019C)
  (NV097_SET_CONTEXT_DMA_VERTEX_B #x01A0) (NV097_SET_CONTEXT_DMA_SEMAPHORE #x01A4)
  (NV097_SET_CONTEXT_DMA_REPORT #x01A8) (NV097_SET_SEMAPHORE_OFFSET #x1D6C))

(defmethod-kel NV097_NO_OPERATION #x0100 (value)
  "a NOP with a nonzero parameter traps: PGRAPH's ERROR interrupt, and the pusher waits until the CPU
   clears it ([XEMU] pgraph.c: the BIOS uses it as a software method)"
  (when (/= value 0)
    (setf (nreg pgraph-trapped-addr)
          (logior (ash (logand (nreg pgraph-ctx-user) #x1F000000) -4) #x100)
          (nreg pgraph-trapped-data-low) value
          (nreg pgraph-nsource) 1
          (nreg pgraph-intr) (logior (nreg pgraph-intr) (ash 1 20))
          (nv2a-wait-nop nv2a) 1)
    (nv2a-update-irq nv2a)))

(define-kel-registers (NV097_WAIT_FOR_IDLE #x0110))

;; the flip counters live in PGRAPH_SURFACE: WRITE_3D bits 20-22, READ_3D 24-26, MODULO_3D 28-30
(defmethod-kel NV097_SET_FLIP_READ #x0120 (value)
  (setf (nreg pgraph-surface) (dpb value (byte 3 24) (nreg pgraph-surface))))
(defmethod-kel NV097_SET_FLIP_WRITE #x0124 (value)
  (setf (nreg pgraph-surface) (dpb value (byte 3 20) (nreg pgraph-surface))))
(defmethod-kel NV097_SET_FLIP_MODULO #x0128 (value)
  (setf (nreg pgraph-surface) (dpb value (byte 3 28) (nreg pgraph-surface))))
(defmethod-kel NV097_FLIP_INCREMENT_WRITE #x012C (value)
  (pgraph-surface-step nv2a 20))
(defmethod-kel NV097_FLIP_STALL #x0130 (value)
  "the pusher waits until READ_3D differs from WRITE_3D: until the display took the frame"
  (setf (nv2a-wait-flip nv2a) 1))

(defmethod-kel NV097_BACK_END_WRITE_SEMAPHORE_RELEASE #x1D70 (value)
  "VALUE to the semaphore DMA object at SEMAPHORE_OFFSET"
  (nv2a-ram-write32 (logand (+ (nv2a-dma-address nv2a (kreg NV097_SET_CONTEXT_DMA_SEMAPHORE))
                               (kreg NV097_SET_SEMAPHORE_OFFSET))
                            #x07FFFFFF)
                    value))

;;; ---- surfaces ------------------------------------------------------------------------------------

(defkel-derive nv2a-derive-surface ()
  "the colour and zeta surfaces, the pass, the viewport and scissor from SURFACE_* and the context DMAs"
  (let* ((fmt (kreg NV097_SET_SURFACE_FORMAT))
         (h (kreg NV097_SET_SURFACE_CLIP_HORIZONTAL)) (v (kreg NV097_SET_SURFACE_CLIP_VERTICAL))
         (x (logand h #xFFFF)) (w (ash h -16)) (y (logand v #xFFFF)) (hh (ash v -16))
         (pitch (kreg NV097_SET_SURFACE_PITCH))
         (layout (if (= (bit-field fmt 8 4) 2) (gfx-code texture-layout morton) (gfx-code texture-layout linear))))
    (setf (gs color-target count) 1
          (gs color-target 0 format) (nv2a-color-format-code (bit-field fmt 0 4))
          (gs depth-target format) (nv2a-zeta-format-code (bit-field fmt 4 4))
          (gs attachment 0 address) (logand (+ (nv2a-dma-address nv2a (kreg NV097_SET_CONTEXT_DMA_COLOR))
                                                (kreg NV097_SET_SURFACE_COLOR_OFFSET))
                                             #x07FFFFFF)
          (gs attachment 0 pitch) (logand pitch #xFFFF)
          (gs attachment 0 layout) layout
          (gs depth-attachment address) (logand (+ (nv2a-dma-address nv2a (kreg NV097_SET_CONTEXT_DMA_ZETA))
                                                    (kreg NV097_SET_SURFACE_ZETA_OFFSET))
                                                 #x07FFFFFF)
          (gs depth-attachment pitch) (ash pitch -16)
          (gs depth-attachment layout) layout
          (gs pass active) 1 (gs pass x) x (gs pass y) y (gs pass width) w (gs pass height) hh
          (gs viewport count) 1
          (gs viewport 0 x) (float x 1.0) (gs viewport 0 y) (float y 1.0)
          (gs viewport 0 width) (float w 1.0) (gs viewport 0 height) (float hh 1.0)
          (gs scissor count) 1
          (gs scissor 0 x) x (gs scissor 0 y) y (gs scissor 0 width) w (gs scissor 0 height) hh)))

(defmethods-kel ((NV097_SET_CONTEXT_DMA_COLOR #x0194) (NV097_SET_CONTEXT_DMA_ZETA #x0198)
                 (NV097_SET_SURFACE_CLIP_HORIZONTAL #x0200) (NV097_SET_SURFACE_CLIP_VERTICAL #x0204)
                 (NV097_SET_SURFACE_FORMAT #x0208) (NV097_SET_SURFACE_PITCH #x020C)
                 (NV097_SET_SURFACE_COLOR_OFFSET #x0210) (NV097_SET_SURFACE_ZETA_OFFSET #x0214))
    (value)
  (nv2a-derive-surface nv2a))

;;; ---- the register combiners (combine.lisp has their meaning) ----------------------------------------

(defkel-derive nv2a-derive-combiners ()
  "the combiner words into the abstract RC-STAGE and RC-FINAL groups"
  (let ((ctl (kreg NV097_SET_COMBINER_CONTROL)))
    (setf (gs rc-stage count) (min 8 (logand ctl #xFF))
          (gs rc-final flags) (ash ctl -8)
          (gs rc-final in0) (kreg NV097_SET_COMBINER_SPECULAR_FOG_CW0)
          (gs rc-final in1) (kreg NV097_SET_COMBINER_SPECULAR_FOG_CW1)
          (gs rc-final enable) (b2i (or (/= (kreg NV097_SET_COMBINER_SPECULAR_FOG_CW0) 0)
                                        (/= (kreg NV097_SET_COMBINER_SPECULAR_FOG_CW1) 0)))
          (gs rc-final factor0) (kreg NV097_SET_SPECULAR_FOG_FACTOR 0)
          (gs rc-final factor1) (kreg NV097_SET_SPECULAR_FOG_FACTOR 1)
          (gs rc-final stage-program) (kreg NV097_SET_SHADER_STAGE_PROGRAM)
          (gs rc-final other-input) (kreg NV097_SET_SHADER_OTHER_STAGE_INPUT)
          (gs rc-final dot-mapping) (kreg NV097_SET_DOT_RGBMAPPING))
    (dotimes (i 8)
      (setf (gs rc-stage i color-in) (kreg NV097_SET_COMBINER_COLOR_ICW i)
            (gs rc-stage i color-out) (kreg NV097_SET_COMBINER_COLOR_OCW i)
            (gs rc-stage i alpha-in) (kreg NV097_SET_COMBINER_ALPHA_ICW i)
            (gs rc-stage i alpha-out) (kreg NV097_SET_COMBINER_ALPHA_OCW i)
            (gs rc-stage i factor0) (kreg NV097_SET_COMBINER_FACTOR0 i)
            (gs rc-stage i factor1) (kreg NV097_SET_COMBINER_FACTOR1 i)))))

(defmethods-kel ((NV097_SET_COMBINER_ALPHA_ICW (#x0260 8 4)) (NV097_SET_COMBINER_FACTOR0 (#x0A60 8 4))
                 (NV097_SET_COMBINER_FACTOR1 (#x0A80 8 4)) (NV097_SET_COMBINER_ALPHA_OCW (#x0AA0 8 4))
                 (NV097_SET_COMBINER_COLOR_ICW (#x0AC0 8 4)) (NV097_SET_COMBINER_COLOR_OCW (#x1E40 8 4))
                 (NV097_SET_SPECULAR_FOG_FACTOR (#x1E20 2 4)))
    (value i)
  (nv2a-derive-combiners nv2a))

(defmethods-kel ((NV097_SET_COMBINER_SPECULAR_FOG_CW0 #x0288) (NV097_SET_COMBINER_SPECULAR_FOG_CW1 #x028C)
                 (NV097_SET_COMBINER_CONTROL #x1E60) (NV097_SET_SHADER_STAGE_PROGRAM #x1E70)
                 (NV097_SET_DOT_RGBMAPPING #x1E74) (NV097_SET_SHADER_OTHER_STAGE_INPUT #x1E78))
    (value)
  (nv2a-derive-combiners nv2a))

;;; ---- raster, depth, stencil, blend ---------------------------------------------------------------

;; CONTROL0: bit 0 stencil write, bit 12 Z_FORMAT (a float depth buffer), bit 16 Z_PERSPECTIVE (w
;; buffering). The float and w depth buffers are not described: their surfaces would need their own
;; encodings ([XEMU] converts f16/f24 depths), so they are refused by name.
(defmethod-kel NV097_SET_CONTROL0 #x0290 (value)
  (when (/= (logand value #x11000) 0)
    (kel-refuse nv2a #x290 "NV097_SET_CONTROL0 with a float (Z_FORMAT) or w (Z_PERSPECTIVE) depth buffer")))

(define-kel-registers
  ;; the fixed vertex path's state: read by its semantics (combine.lisp, ffvp)
  (NV097_SET_LIGHT_CONTROL #x0294) (NV097_SET_COLOR_MATERIAL #x0298) (NV097_SET_FOG_GEN_MODE #x02A0)
  (NV097_SET_LIGHTING_ENABLE #x0314) (NV097_SET_POINT_PARAMS_ENABLE #x0318) (NV097_SET_SKIN_MODE #x0328)
  (NV097_SET_NORMALIZATION_ENABLE #x03A4) (NV097_SET_MATERIAL_EMISSION (#x03A8 3 4))
  (NV097_SET_MATERIAL_ALPHA #x03B4) (NV097_SET_SPECULAR_ENABLE #x03B8) (NV097_SET_LIGHT_ENABLE_MASK #x03BC)
  (NV097_SET_TEXGEN_S (#x03C0 4 16)) (NV097_SET_TEXGEN_T (#x03C4 4 16)) (NV097_SET_TEXGEN_R (#x03C8 4 16))
  (NV097_SET_TEXGEN_Q (#x03CC 4 16)) (NV097_SET_TEXTURE_MATRIX_ENABLE (#x0420 4 4))
  (NV097_SET_FOG_PARAMS (#x09C0 3 4)) (NV097_SET_TEXGEN_VIEW_MODEL #x09CC)
  (NV097_SET_SPECULAR_PARAMS (#x09E0 6 4)) (NV097_SET_SCENE_AMBIENT_COLOR (#x0A10 3 4))
  (NV097_SET_POINT_PARAMS (#x0A30 8 4)) (NV097_SET_COLOR_KEY_COLOR (#x0AE0 4 4))
  (NV097_SET_BACK_LIGHT (#x0C00 128 4)) (NV097_SET_LIGHT (#x1000 256 4))
  (NV097_SET_BACK_SCENE_AMBIENT_COLOR (#x17A0 3 4)) (NV097_SET_BACK_MATERIAL_ALPHA #x17AC)
  (NV097_SET_BACK_MATERIAL_EMISSION (#x17B0 3 4)) (NV097_SET_LIGHT_TWO_SIDE_ENABLE #x17C4)
  (NV097_SET_EYE_DIRECTION (#x17E0 3 4)) (NV097_SET_SHADER_CLIP_PLANE_MODE #x17F8)
  (NV097_SET_EYE_VECTOR (#x181C 3 4)) (NV097_SET_SPECULAR_PARAMS_BACK (#x1E28 6 4))
  (NV097_SET_SHADOW_ZSLOPE_THRESHOLD #x1E68)
  (NV097_SET_TRANSFORM_PROGRAM_CXT_WRITE_EN #x1E98)
  ;; what CLEAR_SURFACE reads
  (NV097_SET_ZSTENCIL_CLEAR_VALUE #x1D8C) (NV097_SET_COLOR_CLEAR_VALUE #x1D90)
  (NV097_SET_CLEAR_RECT_HORIZONTAL #x1D98) (NV097_SET_CLEAR_RECT_VERTICAL #x1D9C)
  ;; the vertex arrays, read when a draw ends
  (NV097_SET_VERTEX_DATA_ARRAY_OFFSET (#x1720 16 4)) (NV097_SET_VERTEX_DATA_ARRAY_FORMAT (#x1760 16 4)))

(define-kel-unrun
  ;; the window clip rectangles (the scissor is the surface's), smooth points, lines and polygons,
  ;; the z-pass reports, the vertex state programs, the depth clamp control, antialiasing, shadow
  ;; depth compare, the point size
  (NV097_SET_WINDOW_CLIP_TYPE #x02B4) (NV097_SET_WINDOW_CLIP_HORIZONTAL (#x02C0 8 4))
  (NV097_SET_WINDOW_CLIP_VERTICAL (#x02E0 8 4))
  (NV097_SET_POINT_SMOOTH_ENABLE #x031C) (NV097_SET_LINE_SMOOTH_ENABLE #x0320)
  (NV097_SET_POLY_SMOOTH_ENABLE #x0324) (NV097_SET_POINT_SIZE #x043C)
  (NV097_SET_CLIP_MIN #x0394) (NV097_SET_CLIP_MAX #x0398)
  (NV097_CLEAR_REPORT_VALUE #x17C8) (NV097_SET_ZPASS_PIXEL_COUNT_ENABLE #x17CC) (NV097_GET_REPORT #x17D0)
  (NV097_SET_ZMIN_MAX_CONTROL #x1D78) (NV097_SET_ANTI_ALIASING_CONTROL #x1D7C)
  (NV097_SET_SHADOW_DEPTH_FUNC #x1E6C)
  (NV097_SET_TRANSFORM_DATA (#x1E80 4 4)) (NV097_LAUNCH_TRANSFORM_PROGRAM #x1E90))

(defmethod-kel NV097_SET_FOG_MODE #x029C (value)
  (setf (gs fog source) (gfx-code fog-source vertex)))
(defmethod-kel NV097_SET_FOG_ENABLE #x02A4 (value)
  (setf (gs fog enable) (b2i (/= value 0))))
(defmethod-kel NV097_SET_FOG_COLOR #x02A8 (value)
  "ABGR: red in the low byte"
  (setf (gs fog r) (bit-field value 0 8) (gs fog g) (bit-field value 8 8) (gs fog b) (bit-field value 16 8)))

(defmethod-kel NV097_SET_ALPHA_TEST_ENABLE #x0300 (value)
  (setf (gs alpha-test enable) (b2i (/= value 0))))
(defmethod-kel NV097_SET_ALPHA_FUNC #x033C (value)
  (setf (gs alpha-test compare) (kel->gfx compare-op value)))
(defmethod-kel NV097_SET_ALPHA_REF #x0340 (value)
  (setf (gs alpha-test reference) (/ (float (logand value #xFF) 1.0) 255.0)))

(defmethod-kel NV097_SET_BLEND_ENABLE #x0304 (value)
  (setf (gs blend count) 1 (gs blend 0 enable) (b2i (/= value 0))))
(defmethod-kel NV097_SET_BLEND_FUNC_SFACTOR #x0344 (value)
  (setf (gs blend 0 src-color) (kel->gfx blend-factor value) (gs blend 0 src-alpha) (kel->gfx blend-factor value)))
(defmethod-kel NV097_SET_BLEND_FUNC_DFACTOR #x0348 (value)
  (setf (gs blend 0 dst-color) (kel->gfx blend-factor value) (gs blend 0 dst-alpha) (kel->gfx blend-factor value)))
(defmethod-kel NV097_SET_BLEND_COLOR #x034C (value)
  "ARGB8888"
  (setf (gs blend-constant r) (/ (float (bit-field value 16 8) 1.0) 255.0)
        (gs blend-constant g) (/ (float (bit-field value 8 8) 1.0) 255.0)
        (gs blend-constant b) (/ (float (bit-field value 0 8) 1.0) 255.0)
        (gs blend-constant a) (/ (float (bit-field value 24 8) 1.0) 255.0)))
(defmethod-kel NV097_SET_BLEND_EQUATION #x0350 (value)
  (setf (gs blend 0 color-op) (kel->gfx blend-op value) (gs blend 0 alpha-op) (kel->gfx blend-op value)))
(defmethod-kel NV097_SET_COLOR_MASK #x0358 (value)
  "B bit 0, G bit 8, R bit 16, A bit 24; the abstract mask is R G B A from bit 0"
  (setf (gs blend 0 write-mask) (logior (bit-at value 16) (ash (bit-at value 8) 1) (ash (bit-at value 0) 2)
                                        (ash (bit-at value 24) 3))))
(defmethod-kel NV097_SET_LOGIC_OP_ENABLE #x17BC (value)
  (setf (gs logic-op enable) (b2i (/= value 0))))
(defmethod-kel NV097_SET_LOGIC_OP #x17C0 (value)
  (setf (gs logic-op op) (kel->gfx logic-op value)))
(defmethod-kel NV097_SET_DITHER_ENABLE #x0310 (value)
  (setf (gs raster dither) (b2i (/= value 0))))

(defmethod-kel NV097_SET_DEPTH_TEST_ENABLE #x030C (value)
  (setf (gs depth test) (b2i (/= value 0))))
(defmethod-kel NV097_SET_DEPTH_FUNC #x0354 (value)
  (setf (gs depth compare) (kel->gfx compare-op value)))
(defmethod-kel NV097_SET_DEPTH_MASK #x035C (value)
  (setf (gs depth write) (b2i (/= value 0))))

;; NV2A stencil is one-sided: both abstract faces take the same values
(defmethod-kel NV097_SET_STENCIL_TEST_ENABLE #x032C (value)
  (setf (gs stencil test) (b2i (/= value 0))))
(defmethod-kel NV097_SET_STENCIL_MASK #x0360 (value)
  (setf (gs stencil-face 0 write-mask) (logand value #xFF) (gs stencil-face 1 write-mask) (logand value #xFF)))
(defmethod-kel NV097_SET_STENCIL_FUNC #x0364 (value)
  (setf (gs stencil-face 0 compare) (kel->gfx compare-op value) (gs stencil-face 1 compare) (kel->gfx compare-op value)))
(defmethod-kel NV097_SET_STENCIL_FUNC_REF #x0368 (value)
  (setf (gs stencil-face 0 reference) (logand value #xFF) (gs stencil-face 1 reference) (logand value #xFF)))
(defmethod-kel NV097_SET_STENCIL_FUNC_MASK #x036C (value)
  (setf (gs stencil-face 0 compare-mask) (logand value #xFF) (gs stencil-face 1 compare-mask) (logand value #xFF)))
(defmethod-kel NV097_SET_STENCIL_OP_FAIL #x0370 (value)
  (setf (gs stencil-face 0 fail-op) (kel->gfx stencil-op value) (gs stencil-face 1 fail-op) (kel->gfx stencil-op value)))
(defmethod-kel NV097_SET_STENCIL_OP_ZFAIL #x0374 (value)
  (setf (gs stencil-face 0 depth-fail-op) (kel->gfx stencil-op value)
        (gs stencil-face 1 depth-fail-op) (kel->gfx stencil-op value)))
(defmethod-kel NV097_SET_STENCIL_OP_ZPASS #x0378 (value)
  (setf (gs stencil-face 0 pass-op) (kel->gfx stencil-op value) (gs stencil-face 1 pass-op) (kel->gfx stencil-op value)))

(defmethod-kel NV097_SET_SHADE_MODE #x037C (value)
  (setf (gs raster shade-model) (kel->gfx shade-model value)))
(defmethod-kel NV097_SET_FRONT_POLYGON_MODE #x038C (value)
  (setf (gs raster polygon-mode-front) (kel->gfx polygon-mode value)))
(defmethod-kel NV097_SET_BACK_POLYGON_MODE #x0390 (value)
  (setf (gs raster polygon-mode-back) (kel->gfx polygon-mode value)))
(defmethod-kel NV097_SET_FRONT_FACE #x03A0 (value)
  (setf (gs raster front-face) (kel->gfx front-face value)))
(defmethod-kel NV097_SET_PROVOKING_VERTEX #x09FC (value)
  "0 last, 1 first"
  (setf (gs raster provoking-vertex)
        (if (= value 1) (gfx-code provoking-vertex first-vertex) (gfx-code provoking-vertex last-vertex))))

(defkel-derive nv2a-derive-cull ()
  (setf (gs raster cull-mode)
        (if (= (kreg NV097_SET_CULL_FACE_ENABLE) 0)
            (gfx-code cull-mode none)
            (kel->gfx cull-mode (kreg NV097_SET_CULL_FACE)))))
(defmethods-kel ((NV097_SET_CULL_FACE_ENABLE #x0308) (NV097_SET_CULL_FACE #x039C)) (value)
  (nv2a-derive-cull nv2a))

;; the depth bias: the fill enable is the abstract one; point and line offsets are refused when set
(defkel-derive nv2a-derive-depth-bias ()
  (setf (gs depth-bias enable) (b2i (/= (kreg NV097_SET_POLY_OFFSET_FILL_ENABLE) 0))
        (gs depth-bias slope) (kreg-f NV097_SET_POLYGON_OFFSET_SCALE_FACTOR)
        (gs depth-bias constant) (kreg-f NV097_SET_POLYGON_OFFSET_BIAS)))
(defmethods-kel ((NV097_SET_POLY_OFFSET_FILL_ENABLE #x0338) (NV097_SET_POLYGON_OFFSET_SCALE_FACTOR #x0384)
                 (NV097_SET_POLYGON_OFFSET_BIAS #x0388))
    (value)
  (nv2a-derive-depth-bias nv2a))
(defmethods-kel ((NV097_SET_POLY_OFFSET_POINT_ENABLE #x0330) (NV097_SET_POLY_OFFSET_LINE_ENABLE #x0334)) (value)
  (when (/= value 0)
    (kel-refuse nv2a #x330 "NV097_SET_POLY_OFFSET_POINT_ENABLE/LINE_ENABLE (a depth bias on points or lines)")))

;;; ---- the transform constants and program -----------------------------------------------------------

;; The fixed path's matrices and vectors are rows of the transform constants ([XEMU] nv2a_regs.h
;; NV_IGRAPH_XF_XFCTX_*): CMAT0 0, PMAT0 4, MMATn 8 + 8n, IMMATn 12 + 8n, EYEP 56, FOG 57, VPSCL 58,
;; VPOFF 59, TGnMAT 64 + 8n, TnMAT 68 + 8n. Element I of a matrix method is row I / 4, column I mod 4.
(defmacro const-word (row col) `(aref (nv2a-constants nv2a) (+ (* 4 ,row) ,col)))

(defmethod-kel NV097_SET_PROJECTION_MATRIX (#x0440 16 4) (value i)
  (setf (const-word (+ 4 (ash i -2)) (logand i 3)) value))
(defmethod-kel NV097_SET_MODEL_VIEW_MATRIX (#x0480 64 4) (value i)
  (setf (const-word (+ 8 (* 8 (ash i -4)) (ash (logand i 15) -2)) (logand i 3)) value))
(defmethod-kel NV097_SET_INVERSE_MODEL_VIEW_MATRIX (#x0580 64 4) (value i)
  (setf (const-word (+ 12 (* 8 (ash i -4)) (ash (logand i 15) -2)) (logand i 3)) value))
(defmethod-kel NV097_SET_COMPOSITE_MATRIX (#x0680 16 4) (value i)
  (setf (const-word (ash i -2) (logand i 3)) value))
(defmethod-kel NV097_SET_TEXTURE_MATRIX (#x06C0 64 4) (value i)
  (setf (const-word (+ 68 (* 8 (ash i -4)) (ash (logand i 15) -2)) (logand i 3)) value))
(defmethod-kel NV097_SET_TEXGEN_PLANE (#x0840 64 4) (value i)
  "S T R Q planes of the four units: unit I / 16"
  (setf (const-word (+ 64 (* 8 (ash i -4)) (ash (logand i 15) -2)) (logand i 3)) value))
(defmethod-kel NV097_SET_FOG_PLANE (#x09D0 4 4) (value i)
  (setf (const-word 57 i) value))
(defmethod-kel NV097_SET_VIEWPORT_OFFSET (#x0A20 4 4) (value i)
  (setf (const-word 59 i) value))
(defmethod-kel NV097_SET_EYE_POSITION (#x0A50 4 4) (value i)
  (setf (const-word 56 i) value))
(defmethod-kel NV097_SET_VIEWPORT_SCALE (#x0AF0 4 4) (value i)
  (setf (const-word 58 i) value))

;; the upload pointers are the registers of the LOAD methods; each fourth word moves one on
(define-kel-registers
  (NV097_SET_TRANSFORM_PROGRAM_LOAD #x1E9C) (NV097_SET_TRANSFORM_PROGRAM_START #x1EA0)
  (NV097_SET_TRANSFORM_CONSTANT_LOAD #x1EA4) (NV097_SET_TRANSFORM_EXECUTION_MODE #x1E94))

(defmethod-kel NV097_SET_TRANSFORM_PROGRAM (#x0B00 32 4) (value i)
  (let ((slot (kreg NV097_SET_TRANSFORM_PROGRAM_LOAD)))
    (if (>= slot 136)
        (kel-refuse nv2a #xB00 "NV097_SET_TRANSFORM_PROGRAM past slot 135 (the program has 136)")
        (progn
          (setf (aref (nv2a-program nv2a) (+ (* 4 slot) (logand i 3))) value)
          (when (= (logand i 3) 3) (setf (kreg NV097_SET_TRANSFORM_PROGRAM_LOAD) (+ slot 1)))))))

(defmethod-kel NV097_SET_TRANSFORM_CONSTANT (#x0B80 32 4) (value i)
  (let ((row (kreg NV097_SET_TRANSFORM_CONSTANT_LOAD)))
    (if (>= row 192)
        (kel-refuse nv2a #xB80 "NV097_SET_TRANSFORM_CONSTANT past constant 191 (there are 192)")
        (progn
          (setf (const-word row (logand i 3)) value)
          (when (= (logand i 3) 3) (setf (kreg NV097_SET_TRANSFORM_CONSTANT_LOAD) (+ row 1)))))))

(defun nv2a-program-identity (nv2a)
  "the vertex program's identity: 0 for the fixed path (EXECUTION_MODE 0), else a 64-bit FNV-1a hash of
   the slots from PROGRAM_START to the first with its FINAL bit"
  (declare (type nv2a nv2a))
  (if (/= (logand (kreg NV097_SET_TRANSFORM_EXECUTION_MODE) 3) 2)
      0
      (let ((h #xCBF29CE484222325) (s (min 135 (kreg NV097_SET_TRANSFORM_PROGRAM_START))) (done 0))
        (declare (type u64 h) (type u32 s) (type u8 done))
        (dotimes (n 136)
          (when (= done 0)
            (dotimes (k 4)
              (setq h (wrap 64 (* (logxor h (aref (nv2a-program nv2a) (+ (* 4 s) k))) #x100000001B3))))
            (if (or (/= (logand (aref (nv2a-program nv2a) (+ (* 4 s) 3)) 1) 0) (>= s 135))
                (setq done 1)
                (setq s (+ s 1)))))
        h)))

;;; ---- textures ------------------------------------------------------------------------------------

;; SET_TEXTURE_FILTER's MIN: 1 box, 2 tent at level 0; 3 box, 4 tent with the nearest level; 5 box, 6
;; tent between levels; 7 convolution at level 0. MAG: 1 box, 2 tent, 4 convolution ([XEMU] nv2a_regs.h)
(defkel-derive nv2a-derive-texture ((u u8))
  "texture unit U and its sampler from SET_TEXTURE_* ([XEMU] pgraph.c, texture.c)"
  (let* ((fmt (kreg NV097_SET_TEXTURE_FORMAT u))
         (c (bit-field fmt 8 8)) (dim (bit-field fmt 4 4))
         (code (nv2a-texture-format-code c))
         (lu (bit-field fmt 20 4)) (lv (bit-field fmt 24 4)) (lp (bit-field fmt 28 4))
         (swz (nv2a-texture-swizzled c))
         (rect (kreg NV097_SET_TEXTURE_IMAGE_RECT u))
         (ctl0 (kreg NV097_SET_TEXTURE_CONTROL0 u))
         (filter (kreg NV097_SET_TEXTURE_FILTER u))
         (addr (kreg NV097_SET_TEXTURE_ADDRESS u))
         (mn (bit-field filter 16 8)) (mg (bit-field filter 24 4))
         (bias (bit-field filter 0 13))
         (dma (if (= (logand fmt 3) 2) (kreg NV097_SET_CONTEXT_DMA_B) (kreg NV097_SET_CONTEXT_DMA_A)))
         (on (b2i (and (/= (bit-at ctl0 30) 0) (/= code 0)))))
    (when (and (/= (bit-at ctl0 30) 0) (= code 0))
      (kel-refuse nv2a (+ #x1B04 (* 64 u))
                  "NV097_SET_TEXTURE_FORMAT with a colour format not described (palette, YUV, float depth)"))
    (setf (gs texture u enable) on
          (gs texture u kind) (cond ((/= (bit-at fmt 2) 0) (gfx-code texture-kind cube))
                                    ((= dim 3) (gfx-code texture-kind d3))
                                    (t (gfx-code texture-kind d2)))
          (gs texture u format) code
          (gs texture u address) (logand (+ (nv2a-dma-address nv2a dma) (kreg NV097_SET_TEXTURE_OFFSET u))
                                         #x07FFFFFF)
          (gs texture u layout) (if (= swz 1) (gfx-code texture-layout morton) (gfx-code texture-layout linear))
          (gs texture u pitch) (ash (kreg NV097_SET_TEXTURE_CONTROL1 u) -16)
          (gs texture u width) (if (= swz 1) (ash 1 lu) (ash rect -16))
          (gs texture u height) (if (= dim 1) 1 (if (= swz 1) (ash 1 lv) (logand rect #xFFFF)))
          (gs texture u depth) (if (= dim 3) (ash 1 lp) 1)
          (gs texture u levels) (max 1 (bit-field fmt 16 4))
          (gs texture u border) (bit-at fmt 3)
          (gs sampler u address-u) (kel->gfx address-mode (bit-field addr 0 4))
          (gs sampler u address-v) (kel->gfx address-mode (bit-field addr 8 4))
          (gs sampler u address-w) (kel->gfx address-mode (bit-field addr 16 4))
          (gs sampler u min-filter) (case mn ((1 3 5) (gfx-code filter nearest)) ((2 4 6) (gfx-code filter linear))
                                      (otherwise (gfx-code filter convolution)))
          (gs sampler u mag-filter) (case mg (1 (gfx-code filter nearest)) (2 (gfx-code filter linear))
                                      (otherwise (gfx-code filter convolution)))
          (gs sampler u mipmap-mode) (case mn ((3 4) (gfx-code mipmap-mode nearest)) ((5 6) (gfx-code mipmap-mode linear))
                                       (otherwise (gfx-code mipmap-mode none)))
          ;; the LOD bias is 13 bits, signed, 8 fraction bits; the LOD clamps 12 bits, 8 fraction bits
          (gs sampler u lod-bias) (/ (float (if (/= (bit-at bias 12) 0) (- bias 8192) bias) 1.0) 256.0)
          (gs sampler u max-lod) (/ (float (bit-field ctl0 6 12) 1.0) 256.0)
          (gs sampler u min-lod) (/ (float (bit-field ctl0 18 12) 1.0) 256.0)
          (gs sampler u border-r) (/ (float (bit-field (kreg NV097_SET_TEXTURE_BORDER_COLOR u) 16 8) 1.0) 255.0)
          (gs sampler u border-g) (/ (float (bit-field (kreg NV097_SET_TEXTURE_BORDER_COLOR u) 8 8) 1.0) 255.0)
          (gs sampler u border-b) (/ (float (bit-field (kreg NV097_SET_TEXTURE_BORDER_COLOR u) 0 8) 1.0) 255.0)
          (gs sampler u border-a) (/ (float (bit-field (kreg NV097_SET_TEXTURE_BORDER_COLOR u) 24 8) 1.0) 255.0))))

(defmethods-kel ((NV097_SET_TEXTURE_OFFSET (#x1B00 4 64)) (NV097_SET_TEXTURE_FORMAT (#x1B04 4 64))
                 (NV097_SET_TEXTURE_ADDRESS (#x1B08 4 64)) (NV097_SET_TEXTURE_CONTROL0 (#x1B0C 4 64))
                 (NV097_SET_TEXTURE_CONTROL1 (#x1B10 4 64)) (NV097_SET_TEXTURE_FILTER (#x1B14 4 64))
                 (NV097_SET_TEXTURE_IMAGE_RECT (#x1B1C 4 64)) (NV097_SET_TEXTURE_BORDER_COLOR (#x1B24 4 64)))
    (value i)
  (nv2a-derive-texture nv2a i))

(define-kel-registers
  ;; read by the combiners' bump environment modes
  (NV097_SET_TEXTURE_SET_BUMP_ENV_MAT0 (#x1B28 4 64)) (NV097_SET_TEXTURE_SET_BUMP_ENV_MAT1 (#x1B2C 4 64))
  (NV097_SET_TEXTURE_SET_BUMP_ENV_MAT2 (#x1B30 4 64)) (NV097_SET_TEXTURE_SET_BUMP_ENV_MAT3 (#x1B34 4 64))
  (NV097_SET_TEXTURE_SET_BUMP_ENV_SCALE (#x1B38 4 64)) (NV097_SET_TEXTURE_SET_BUMP_ENV_OFFSET (#x1B3C 4 64)))

(defmethod-kel NV097_SET_TEXTURE_PALETTE (#x1B20 4 64) (value i)
  (kel-refuse nv2a #x1B20 "NV097_SET_TEXTURE_PALETTE (palette textures)"))

;;; ---- clears --------------------------------------------------------------------------------------

(defmethod-kel NV097_CLEAR_SURFACE #x1D94 (value)
  "Z bit 0, stencil bit 1, R G B A bits 4-7, of CLEAR_RECT (inclusive corners, low half the first)
   with COLOR_CLEAR_VALUE and ZSTENCIL_CLEAR_VALUE as the surface formats read them ([XEMU] pgraph.c)"
  (let* ((cf (bit-field (kreg NV097_SET_SURFACE_FORMAT) 0 4))
         (zf (bit-field (kreg NV097_SET_SURFACE_FORMAT) 4 4))
         (cv (kreg NV097_SET_COLOR_CLEAR_VALUE)) (zv (kreg NV097_SET_ZSTENCIL_CLEAR_VALUE))
         (rh (kreg NV097_SET_CLEAR_RECT_HORIZONTAL)) (rv (kreg NV097_SET_CLEAR_RECT_VERTICAL))
         (x0 (logand rh #xFFFF)) (x1 (ash rh -16)) (y0 (logand rv #xFFFF)) (y1 (ash rv -16))
         (rgb (bit-field value 4 4))
         (wide (case cf ((4 5 6 7 8) t) (otherwise nil)))
         (r (cond (wide (/ (float (bit-field cv 16 8) 1.0) 255.0))
                  ((= cf 3) (/ (float (bit-field cv 11 5) 1.0) 31.0))
                  (t (/ (float (bit-field cv 10 5) 1.0) 31.0))))
         (g (cond (wide (/ (float (bit-field cv 8 8) 1.0) 255.0))
                  ((= cf 3) (/ (float (bit-field cv 5 6) 1.0) 63.0))
                  (t (/ (float (bit-field cv 5 5) 1.0) 31.0))))
         (b (if wide (/ (float (bit-field cv 0 8) 1.0) 255.0) (/ (float (bit-field cv 0 5) 1.0) 31.0)))
         (a (case cf ((1 4) 0.0) (6 (/ (float (bit-field cv 24 7) 1.0) 255.0))
              (7 (/ (float (logior #x80 (bit-field cv 24 7)) 1.0) 255.0))
              (8 (/ (float (bit-field cv 24 8) 1.0) 255.0)) (otherwise 1.0)))
         (depth (if (= zf 1) (/ (float (logand zv #xFFFF) 1.0) 65535.0) (/ (float (ash zv -8) 1.0) 16777215.0)))
         (stencil (if (= zf 1) 0 (logand zv #xFF)))
         (aspects (logior (b2i (/= rgb 0)) (ash (bit-at value 0) 1) (ash (bit-at value 1) 2))))
    (when (and (/= rgb 0) (or (= cf 9) (= cf 10)))
      (kel-refuse nv2a #x1D94 "NV097_CLEAR_SURFACE of a B8 or G8B8 colour surface"))
    (gfx-clear-masked gfx aspects 0 (logior (bit-at rgb 0) (ash (bit-at rgb 1) 1) (ash (bit-at rgb 2) 2)
                                            (ash (bit-at rgb 3) 3))
                      r g b a depth stencil x0 y0 (+ (- x1 x0) 1) (+ (- y1 y0) 1))
    (setf (nv2a-clears nv2a) (wrap 64 (+ (nv2a-clears nv2a) 1)))
    (nv2a-event nv2a +nv2a-event-clear+)))

;;; ---- immediate vertex attributes ---------------------------------------------------------------------

(defmacro attr-word (a k) `(aref (nv2a-attr nv2a) (+ (* 4 ,a) ,k)))

(defun nv2a-vertex-done (nv2a)
  "an immediate-mode vertex ends: its 16 attributes' 64 words to INLINE"
  (declare (type nv2a nv2a))
  (let ((n (nv2a-inline-count nv2a)))
    (if (or (= (nv2a-begin nv2a) 0) (> (+ n 64) 65536))
        (kel-refuse nv2a #x1500 "an immediate vertex outside BEGIN_END, or past 1024 in one draw")
        (progn
          (dotimes (k 64) (setf (aref (nv2a-inline nv2a) (+ n k)) (aref (nv2a-attr nv2a) k)))
          (setf (nv2a-inline-count nv2a) (+ n 64) (nv2a-element-mode nv2a) 4))))
  nil)

(defun nv2a-attr-set (nv2a a k v)
  (declare (type nv2a nv2a) (type u8 a k) (type u32 v))
  (setf (attr-word a k) v)
  nil)

(defun nv2a-attr-s16 (v)
  "the signed low 16 bits of V as a single float's bits"
  (declare (type u32 v))
  (let ((x (logand v #xFFFF)))
    (f32-bits (float (if (>= x #x8000) (- x #x10000) x) 1.0))))

(defmethod-kel NV097_SET_VERTEX3F (#x1500 3 4) (value i)
  (nv2a-attr-set nv2a 0 i value)
  (when (= i 2) (nv2a-attr-set nv2a 0 3 (f32-bits 1.0)) (nv2a-vertex-done nv2a)))
(defmethod-kel NV097_SET_VERTEX4F (#x1518 4 4) (value i)
  (nv2a-attr-set nv2a 0 i value)
  (when (= i 3) (nv2a-vertex-done nv2a)))
(defmethod-kel NV097_SET_NORMAL3F (#x1530 3 4) (value i)
  (nv2a-attr-set nv2a 2 i value))
(defmethod-kel NV097_SET_DIFFUSE_COLOR4F (#x1550 4 4) (value i)
  (nv2a-attr-set nv2a 3 i value))
(defmethod-kel NV097_SET_DIFFUSE_COLOR3F (#x1560 3 4) (value i)
  (nv2a-attr-set nv2a 3 i value) (nv2a-attr-set nv2a 3 3 (f32-bits 1.0)))
(defmethod-kel NV097_SET_SPECULAR_COLOR4F (#x1570 4 4) (value i)
  (nv2a-attr-set nv2a 4 i value))
(defmethod-kel NV097_SET_SPECULAR_COLOR3F (#x1580 3 4) (value i)
  (nv2a-attr-set nv2a 4 i value) (nv2a-attr-set nv2a 4 3 (f32-bits 1.0)))
(defmethod-kel NV097_SET_FOG_COORD #x1698 (value)
  (dotimes (k 4) (nv2a-attr-set nv2a 5 k value)))

(defun nv2a-attr-ub (nv2a a v)
  "a D3DCOLOR (ARGB8888) to attribute A's four components"
  (declare (type nv2a nv2a) (type u8 a) (type u32 v))
  (nv2a-attr-set nv2a a 0 (f32-bits (/ (float (bit-field v 16 8) 1.0) 255.0)))
  (nv2a-attr-set nv2a a 1 (f32-bits (/ (float (bit-field v 8 8) 1.0) 255.0)))
  (nv2a-attr-set nv2a a 2 (f32-bits (/ (float (bit-field v 0 8) 1.0) 255.0)))
  (nv2a-attr-set nv2a a 3 (f32-bits (/ (float (bit-field v 24 8) 1.0) 255.0))))

(defmethod-kel NV097_SET_DIFFUSE_COLOR4UB #x156C (value) (nv2a-attr-ub nv2a 3 value))
(defmethod-kel NV097_SET_SPECULAR_COLOR4UB #x158C (value) (nv2a-attr-ub nv2a 4 value))

(defmacro define-kel-texcoords ()
  "SET_TEXCOORDn_2F/2S/4F/4S for the four units: attribute 9 + n"
  `(progn
     ,@(loop for n from 0 below 4
             for base in '(#x1590 #x15B8 #x15E0 #x1608)
             for a = (+ 9 n)
             nconc
             (list
              `(defmethod-kel ,(intern (format nil "NV097_SET_TEXCOORD~D_2F" n) :isa.nv2a) (,base 2 4) (value i)
                 (nv2a-attr-set nv2a ,a i value)
                 (nv2a-attr-set nv2a ,a 2 0) (nv2a-attr-set nv2a ,a 3 (f32-bits 1.0)))
              `(defmethod-kel ,(intern (format nil "NV097_SET_TEXCOORD~D_2S" n) :isa.nv2a) ,(+ base 8) (value)
                 (nv2a-attr-set nv2a ,a 0 (nv2a-attr-s16 value)) (nv2a-attr-set nv2a ,a 1 (nv2a-attr-s16 (ash value -16)))
                 (nv2a-attr-set nv2a ,a 2 0) (nv2a-attr-set nv2a ,a 3 (f32-bits 1.0)))
              `(defmethod-kel ,(intern (format nil "NV097_SET_TEXCOORD~D_4F" n) :isa.nv2a) (,(+ base 16) 4 4) (value i)
                 (nv2a-attr-set nv2a ,a i value))
              `(defmethod-kel ,(intern (format nil "NV097_SET_TEXCOORD~D_4S" n) :isa.nv2a) (,(+ base 32) 2 4) (value i)
                 (nv2a-attr-set nv2a ,a (* 2 i) (nv2a-attr-s16 value))
                 (nv2a-attr-set nv2a ,a (+ (* 2 i) 1) (nv2a-attr-s16 (ash value -16))))))))
(define-kel-texcoords)

(defun nv2a-attr-sn16 (x)
  "a signed normalised 16-bit X as a single float's bits: max(-1, x / 32767)"
  (declare (type u32 x))
  (let ((s (if (>= x #x8000) (- x #x10000) x)))
    (f32-bits (max -1.0 (/ (float s 1.0) 32767.0)))))

(defmethod-kel NV097_SET_NORMAL3S (#x1540 2 4) (value i)
  "two signed normalised halves a word, the low half first"
  (nv2a-attr-set nv2a 2 (* 2 i) (nv2a-attr-sn16 (logand value #xFFFF)))
  (nv2a-attr-set nv2a 2 (+ (* 2 i) 1) (nv2a-attr-sn16 (ash value -16))))

(defmethod-kel NV097_SET_WEIGHT1F #x169C (value)
  (nv2a-attr-set nv2a 1 0 value) (nv2a-attr-set nv2a 1 1 0) (nv2a-attr-set nv2a 1 2 0)
  (nv2a-attr-set nv2a 1 3 (f32-bits 1.0)))
(defmethod-kel NV097_SET_WEIGHT2F (#x16A0 2 4) (value i)
  (nv2a-attr-set nv2a 1 i value))
(defmethod-kel NV097_SET_WEIGHT3F (#x16B0 3 4) (value i)
  (nv2a-attr-set nv2a 1 i value))
(defmethod-kel NV097_SET_WEIGHT4F (#x16C0 4 4) (value i)
  (nv2a-attr-set nv2a 1 i value))

;; the generic forms: element I of attribute I / (components a method takes)
(defmethod-kel NV097_SET_VERTEX_DATA2F_M (#x1880 32 4) (value i)
  (let ((a (ash i -1)))
    (nv2a-attr-set nv2a a (logand i 1) value)
    (when (= (logand i 1) 1)
      (nv2a-attr-set nv2a a 2 0) (nv2a-attr-set nv2a a 3 (f32-bits 1.0))
      (when (= a 0) (nv2a-vertex-done nv2a)))))
(defmethod-kel NV097_SET_VERTEX_DATA4F_M (#x1A00 64 4) (value i)
  (let ((a (ash i -2)))
    (nv2a-attr-set nv2a a (logand i 3) value)
    (when (and (= a 0) (= (logand i 3) 3)) (nv2a-vertex-done nv2a))))
(defmethod-kel NV097_SET_VERTEX_DATA2S (#x1900 16 4) (value i)
  (nv2a-attr-set nv2a i 0 (nv2a-attr-s16 value)) (nv2a-attr-set nv2a i 1 (nv2a-attr-s16 (ash value -16)))
  (nv2a-attr-set nv2a i 2 0) (nv2a-attr-set nv2a i 3 (f32-bits 1.0))
  (when (= i 0) (nv2a-vertex-done nv2a)))
(defmethod-kel NV097_SET_VERTEX_DATA4UB (#x1940 16 4) (value i)
  "four unsigned bytes, x in the low byte, each / 255"
  (dotimes (k 4) (nv2a-attr-set nv2a i k (f32-bits (/ (float (bit-field value (* 8 k) 8) 1.0) 255.0))))
  (when (= i 0) (nv2a-vertex-done nv2a)))
(defmethod-kel NV097_SET_VERTEX_DATA4S_M (#x1980 32 4) (value i)
  (let ((a (ash i -1)) (h (* 2 (logand i 1))))
    (nv2a-attr-set nv2a a h (nv2a-attr-s16 value)) (nv2a-attr-set nv2a a (+ h 1) (nv2a-attr-s16 (ash value -16)))
    (when (and (= a 0) (= h 2)) (nv2a-vertex-done nv2a))))

;;; ---- draws ---------------------------------------------------------------------------------------

(defkel-derive nv2a-derive-arrays ()
  "the vertex arrays and the program identities as the draw reads them"
  (setf (gs vertex-binding count) 16
        (gs program (gfx-code shade-stage vertex) identity) (nv2a-program-identity nv2a))
  (dotimes (i 16)
    (let* ((f (kreg NV097_SET_VERTEX_DATA_ARRAY_FORMAT i)) (o (kreg NV097_SET_VERTEX_DATA_ARRAY_OFFSET i))
           (type (bit-field f 0 4)) (size (bit-field f 4 4))
           (dma (if (/= (bit-at o 31) 0) (kreg NV097_SET_CONTEXT_DMA_VERTEX_B)
                    (kreg NV097_SET_CONTEXT_DMA_VERTEX_A))))
      (setf (gs vertex-attribute i enable) (b2i (/= (nv2a-vertex-format-code type size) 0))
            (gs vertex-attribute i binding) i
            (gs vertex-attribute i format) (nv2a-vertex-format-code type size)
            (gs vertex-attribute i offset) 0
            (gs vertex-binding i stride) (ash f -8)
            (gs vertex-buffer i address) (logand (+ (nv2a-dma-address nv2a dma) (logand o #x7FFFFFFF)) #x07FFFFFF)))))

(defun nv2a-draw (nv2a kind count first)
  "one draw of the open BEGIN_END"
  (declare (type nv2a nv2a) (type u8 kind) (type u32 count first))
  (let ((gfx (nv2a-gfx nv2a)))
    (nv2a-derive-arrays nv2a)
    (gfx-draw gfx kind count 1 first 0 0)
    (setf (nv2a-draws nv2a) (wrap 64 (+ (nv2a-draws nv2a) 1)))
    (nv2a-event nv2a +nv2a-event-draw+))
  nil)

(defun nv2a-inline-vertex-words (nv2a)
  "the words of one vertex of an inline array: each enabled array's element, in attribute order"
  (declare (type nv2a nv2a))
  (let ((n 0))
    (dotimes (i 16 n)
      (let ((f (kreg NV097_SET_VERTEX_DATA_ARRAY_FORMAT i)))
        (when (/= (bit-field f 4 4) 0)
          (setq n (+ n (ash (+ (nv2a-vertex-format-bytes (bit-field f 0 4) (bit-field f 4 4)) 3) -2))))))))

(defmethod-kel NV097_SET_BEGIN_END #x17FC (value)
  "a topology opens a draw, 0 ends it ([XEMU] pgraph.c: an end without a begin, a begin within one, do nothing)"
  (cond ((/= value 0)
         (when (= (nv2a-begin nv2a) 0)
           (setf (nv2a-begin nv2a) value (nv2a-inline-count nv2a) 0 (nv2a-element-mode nv2a) 0
                 (nv2a-array-count nv2a) 0
                 (gs primitive topology) (kel->gfx topology value))))
        ((/= (nv2a-begin nv2a) 0)
         (case (nv2a-element-mode nv2a)
           (1 (setf (gs index type) (gfx-code index-type uint32) (gs index address) 0)
            (nv2a-draw nv2a (gfx-code draw-kind indexed) (nv2a-inline-count nv2a) 0))
           (2 (let ((w (nv2a-inline-vertex-words nv2a)))
                (if (= w 0)
                    (kel-refuse nv2a #x1818 "NV097_INLINE_ARRAY with no vertex array enabled")
                    (nv2a-draw nv2a (gfx-code draw-kind direct) (floor (nv2a-inline-count nv2a) w) 0))))
           (3 (nv2a-draw nv2a (gfx-code draw-kind direct) (nv2a-array-count nv2a) (nv2a-array-first nv2a)))
           (4 (nv2a-draw nv2a (gfx-code draw-kind direct) (ash (nv2a-inline-count nv2a) -6) 0)))
         (setf (nv2a-begin nv2a) 0 (nv2a-element-mode nv2a) 0))))

(defun nv2a-inline-push (nv2a v)
  (declare (type nv2a nv2a) (type u32 v))
  (let ((n (nv2a-inline-count nv2a)))
    (if (>= n 65536)
        (kel-refuse nv2a #x1818 "a draw of more than 65536 inline words or indices")
        (setf (aref (nv2a-inline nv2a) n) v (nv2a-inline-count nv2a) (+ n 1))))
  nil)

(defmethod-kel NV097_ARRAY_ELEMENT16 #x1800 (value)
  "two 16-bit indices, the low half first"
  (setf (nv2a-element-mode nv2a) 1)
  (nv2a-inline-push nv2a (logand value #xFFFF))
  (nv2a-inline-push nv2a (ash value -16)))
(defmethod-kel NV097_ARRAY_ELEMENT32 #x1808 (value)
  (setf (nv2a-element-mode nv2a) 1)
  (nv2a-inline-push nv2a value))
(defmethod-kel NV097_INLINE_ARRAY #x1818 (value)
  (setf (nv2a-element-mode nv2a) 2)
  (nv2a-inline-push nv2a value))
(defmethod-kel NV097_DRAW_ARRAYS #x1810 (value)
  "START (bits 0-23) and COUNT - 1 (bits 24-31); a range that continues the last joins it"
  (let ((start (logand value #xFFFFFF)) (count (+ (ash value -24) 1)))
    (cond ((and (= (nv2a-element-mode nv2a) 3)
                (= start (+ (nv2a-array-first nv2a) (nv2a-array-count nv2a))))
           (setf (nv2a-array-count nv2a) (+ (nv2a-array-count nv2a) count)))
          (t (when (= (nv2a-element-mode nv2a) 3)
               (nv2a-draw nv2a (gfx-code draw-kind direct) (nv2a-array-count nv2a) (nv2a-array-first nv2a)))
             (setf (nv2a-element-mode nv2a) 3 (nv2a-array-first nv2a) start (nv2a-array-count nv2a) count)))))
