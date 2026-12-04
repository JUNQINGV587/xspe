;;;; sem.lisp - Metal 4 command semantics: effects on the abstract graphics state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One DEFMTL per Metal command (defmtl.lisp). Dynamic encoder state
;;;; commands set the fields of MTL4RenderCommandEncoder; render pass
;;;; begin/end model TBDR load/store actions and programmable blending
;;;; ([[color(n)]]); argument tables bind buffers, vertex strides, textures
;;;; and samplers; residency sets track MTLResidencySet attachment on
;;;; command buffers and queues; draws and dispatches emit events. Pipeline and
;;;; depth-stencil state baking/binding are in pipe.lisp.

(in-package :isa.mtl)

;;; ---- dynamic encoder state (MTL4RenderCommandEncoder) ----------------------------------------------

(defmtl ("MTL4RenderCommandEncoder" "setViewport:") (vp)
  (:cost :dynamic)
  (setf (gs viewport count) 1
        (gs viewport 0 x) (float (mtl-in vp :origin-x) 1.0)
        (gs viewport 0 y) (float (mtl-in vp :origin-y) 1.0)
        (gs viewport 0 width) (float (mtl-in vp :width) 1.0)
        (gs viewport 0 height) (float (mtl-in vp :height) 1.0)
        (gs viewport 0 min-depth) (float (mtl-in vp :znear) 1.0)
        (gs viewport 0 max-depth) (float (mtl-in vp :zfar) 1.0)))

(defmtl ("MTL4RenderCommandEncoder" "setViewports:count:") (vps count)
  (:cost :dynamic)
  (setf (gs viewport count) count)
  (dotimes (i count)
    (setf (gs viewport i x) (float (mtl-in vps i :origin-x) 1.0)
          (gs viewport i y) (float (mtl-in vps i :origin-y) 1.0)
          (gs viewport i width) (float (mtl-in vps i :width) 1.0)
          (gs viewport i height) (float (mtl-in vps i :height) 1.0)
          (gs viewport i min-depth) (float (mtl-in vps i :znear) 1.0)
          (gs viewport i max-depth) (float (mtl-in vps i :zfar) 1.0))))

(defmtl ("MTL4RenderCommandEncoder" "setScissorRect:") (rect)
  (:cost :dynamic)
  (setf (gs scissor count) 1
        (gs scissor 0 x) (mtl-in rect :x)
        (gs scissor 0 y) (mtl-in rect :y)
        (gs scissor 0 width) (mtl-in rect :width)
        (gs scissor 0 height) (mtl-in rect :height)))

(defmtl ("MTL4RenderCommandEncoder" "setScissorRects:count:") (rects count)
  (:cost :dynamic)
  (setf (gs scissor count) count)
  (dotimes (i count)
    (setf (gs scissor i x) (mtl-in rects i :x)
          (gs scissor i y) (mtl-in rects i :y)
          (gs scissor i width) (mtl-in rects i :width)
          (gs scissor i height) (mtl-in rects i :height))))

(defmtl ("MTL4RenderCommandEncoder" "setCullMode:") (mode)
  (:cost :dynamic)
  (setf (gs raster cull-mode) (mtl->gfx cull-mode mode)))

(defmtl ("MTL4RenderCommandEncoder" "setFrontFacingWinding:") (winding)
  (:cost :dynamic)
  (setf (gs raster front-face) (mtl->gfx front-face winding)))

(defmtl ("MTL4RenderCommandEncoder" "setTriangleFillMode:") (mode)
  (:cost :dynamic)
  (let ((m (mtl->gfx polygon-mode mode)))
    (setf (gs raster polygon-mode-front) m
          (gs raster polygon-mode-back) m)))

(defmtl ("MTL4RenderCommandEncoder" "setDepthClipMode:") (mode)
  (:cost :dynamic)
  (let ((clamp (if (= mode (mtl-value MTLDepthClipModeClamp)) 1 0)))
    (setf (gs raster depth-clamp) clamp
          (gs raster depth-clip) (- 1 clamp))))

(defmtl ("MTL4RenderCommandEncoder" "setDepthBias:slopeScale:clamp:") (bias slope clamp)
  (:cost :dynamic)
  (setf (gs depth-bias enable) (if (and (= bias 0.0) (= slope 0.0)) 0 1)
        (gs depth-bias constant) bias
        (gs depth-bias slope) slope
        (gs depth-bias clamp) clamp))

(defmtl ("MTL4RenderCommandEncoder" "setDepthTestMinBound:maxBound:") (min-bound max-bound)
  (:cost :dynamic)
  (setf (gs depth bounds-test) 1
        (gs depth bounds-min) min-bound
        (gs depth bounds-max) max-bound))

(defmtl ("MTL4RenderCommandEncoder" "setBlendColorRed:green:blue:alpha:") (r g b a)
  (:cost :dynamic)
  (setf (gs blend-constant r) r
        (gs blend-constant g) g
        (gs blend-constant b) b
        (gs blend-constant a) a))

(defmtl ("MTL4RenderCommandEncoder" "setStencilReferenceValue:") (ref)
  (:cost :dynamic)
  (setf (gs stencil-face 0 reference) ref
        (gs stencil-face 1 reference) ref))

(defmtl ("MTL4RenderCommandEncoder" "setStencilFrontReferenceValue:backReferenceValue:") (front-ref back-ref)
  (:cost :dynamic)
  (setf (gs stencil-face 0 reference) front-ref
        (gs stencil-face 1 reference) back-ref))

(defmtl ("MTL4RenderCommandEncoder" "setColorStoreAction:atIndex:") (action index)
  (:cost :dynamic)
  (when (< index 8)
    (setf (aref (mtlm-color-store-actions mtl) index) (ldb (byte 8 0) action)))
  nil)

(defmtl ("MTL4RenderCommandEncoder" "setDepthStoreAction:") (action)
  (:cost :dynamic)
  (setf (mtlm-depth-store-action mtl) (ldb (byte 8 0) action))
  nil)

(defmtl ("MTL4RenderCommandEncoder" "setStencilStoreAction:") (action)
  (:cost :dynamic)
  (setf (mtlm-stencil-store-action mtl) (ldb (byte 8 0) action))
  nil)

;;; ---- render pass (TBDR load/store actions, storage modes, programmable blending) -------------------

(defmtl ("MTL4CommandBuffer" "renderCommandEncoderWithDescriptor:") (desc)
  "Begin a Metal 4 TBDR render pass: attachments, storage modes, store actions, and load clears"
  (:cost :pass)
  (let ((w (mtl-in desc :render-target-width))
        (h (mtl-in desc :render-target-height))
        (n (mtl-in desc :color-attachment-count))
        (colors (mtl-in desc :color-attachments))
        (depth (mtl-in desc :depth-attachment))
        (stencil (mtl-in desc :stencil-attachment)))
    (setf (gs pass active) 1
          (gs pass x) 0
          (gs pass y) 0
          (gs pass width) (ldb (byte 32 0) w)
          (gs pass height) (ldb (byte 32 0) h)
          (gs pass layers) (ldb (byte 32 0) (max 1 (mtl-in desc :render-target-array-length))))
    (dotimes (i 8)
      (setf (gs attachment i view) 0 (gs attachment i read) 0))
    (dotimes (i n)
      (let ((c (mtl-elt MtlRenderPassColorDesc colors i)))
        (setf (gs attachment i view) (mtl-read mtl-mem MtlRenderPassColorDesc c :texture)
              (gs attachment i read) (mtl-read mtl-mem MtlRenderPassColorDesc c :read-in-place)
              (aref (mtlm-color-store-actions mtl) i)
              (ldb (byte 8 0) (mtl-read mtl-mem MtlRenderPassColorDesc c :store-action))
              (aref (mtlm-color-storage-modes mtl) i)
              (ldb (byte 8 0) (mtl-read mtl-mem MtlRenderPassColorDesc c :storage-mode)))
        (when (= (mtl-read mtl-mem MtlRenderPassColorDesc c :load-action) (mtl-value MTLLoadActionClear))
          (gfx-clear gfx 1 i
                     (float (mtl-read mtl-mem MtlRenderPassColorDesc c :clear-color.red) 1.0)
                     (float (mtl-read mtl-mem MtlRenderPassColorDesc c :clear-color.green) 1.0)
                     (float (mtl-read mtl-mem MtlRenderPassColorDesc c :clear-color.blue) 1.0)
                     (float (mtl-read mtl-mem MtlRenderPassColorDesc c :clear-color.alpha) 1.0)
                     0.0 0 0 0 (ldb (byte 32 0) w) (ldb (byte 32 0) h)))))
    (setf (gs depth-attachment view)
          (if (= depth 0) 0 (mtl-read mtl-mem MtlRenderPassDepthDesc depth :texture)))
    (setf (gs depth-attachment stencil-view)
          (if (= stencil 0) 0 (mtl-read mtl-mem MtlRenderPassStencilDesc stencil :texture)))
    (unless (= depth 0)
      (setf (mtlm-depth-store-action mtl)
            (ldb (byte 8 0) (mtl-read mtl-mem MtlRenderPassDepthDesc depth :store-action))
            (mtlm-depth-storage-mode mtl)
            (ldb (byte 8 0) (mtl-read mtl-mem MtlRenderPassDepthDesc depth :storage-mode))))
    (unless (= stencil 0)
      (setf (mtlm-stencil-store-action mtl)
            (ldb (byte 8 0) (mtl-read mtl-mem MtlRenderPassStencilDesc stencil :store-action))))
    (let ((aspects (logior (if (and (/= depth 0)
                                    (= (mtl-read mtl-mem MtlRenderPassDepthDesc depth :load-action)
                                       (mtl-value MTLLoadActionClear)))
                               2 0)
                           (if (and (/= stencil 0)
                                    (= (mtl-read mtl-mem MtlRenderPassStencilDesc stencil :load-action)
                                       (mtl-value MTLLoadActionClear)))
                               4 0))))
      (unless (= aspects 0)
        (gfx-clear gfx aspects 0 0.0 0.0 0.0 0.0
                   (if (= depth 0) 0.0
                       (float (mtl-read mtl-mem MtlRenderPassDepthDesc depth :clear-depth) 1.0))
                   (if (= stencil 0) 0
                       (mtl-read mtl-mem MtlRenderPassStencilDesc stencil :clear-stencil))
                   0 0 (ldb (byte 32 0) w) (ldb (byte 32 0) h)))))
  #xE4C00001)

(defmtl ("MTL4CommandEncoder" "endEncoding") ()
  (:cost :pass)
  (setf (gs pass active) 0))

;;; ---- argument tables and bindings ------------------------------------------------------------------

(defmtl ("MTLDevice" "newArgumentTableWithDescriptor:error:") (desc err)
  "allocate a new MTL4ArgumentTable slot in the model"
  (:cost :other)
  (let ((s (mtlm-arg-count mtl)))
    (when (< s (mtl-arg-capacity))
      (dotimes (b 21) (setf (aref (mtlm-arg-type mtl) (+ (* s 21) b)) 0))
      (setf (mtlm-arg-count mtl) (+ s 1)
            (mtlm-active-arg-table mtl) s)
      (mtl-arg-handle s))))

(defmtl ("MTL4ArgumentTable" "setAddress:atIndex:") (addr index)
  "bind a buffer GPU address at buffer slot INDEX (0..15 update vertex-buffer)"
  (:cost :bind)
  (let ((s (mtlm-active-arg-table mtl)))
    (when (< index 21)
      (let ((e (+ (* s 21) index)))
        (setf (aref (mtlm-arg-type mtl) e) 3
              (aref (mtlm-arg-buffer mtl) e) addr))))
  (when (< index 16)
    (setf (gs vertex-buffer index buffer) addr
          (gs vertex-buffer index offset) 0
          (gs vertex-buffer index size) 0)))

(defmtl ("MTL4ArgumentTable" "setAddress:attributeStride:atIndex:") (addr stride index)
  "bind a vertex buffer GPU address and dynamic attribute stride at slot INDEX"
  (:cost :bind)
  (let ((s (mtlm-active-arg-table mtl)))
    (when (< index 21)
      (let ((e (+ (* s 21) index)))
        (setf (aref (mtlm-arg-type mtl) e) 3
              (aref (mtlm-arg-buffer mtl) e) addr
              (aref (mtlm-arg-stride mtl) e) stride))))
  (when (< index 16)
    (setf (gs vertex-buffer index buffer) addr
          (gs vertex-buffer index offset) 0
          (gs vertex-buffer index size) 0
          (gs vertex-binding index stride) (ldb (byte 32 0) stride))))

(defmtl ("MTL4ArgumentTable" "setTexture:atIndex:") (resource-id index)
  (:cost :other)
  (let ((s (mtlm-active-arg-table mtl)))
    (when (< index 21)
      (let ((e (+ (* s 21) index)))
        (setf (aref (mtlm-arg-type mtl) e) 1
              (aref (mtlm-arg-texture mtl) e) resource-id))))
  nil)

(defmtl ("MTL4ArgumentTable" "setSamplerState:atIndex:") (resource-id index)
  (:cost :other)
  (let ((s (mtlm-active-arg-table mtl)))
    (when (< index 21)
      (let ((e (+ (* s 21) index)))
        (when (= (aref (mtlm-arg-type mtl) e) 0)
          (setf (aref (mtlm-arg-type mtl) e) 2))
        (setf (aref (mtlm-arg-sampler mtl) e) resource-id))))
  nil)

(defmtl ("MTL4RenderCommandEncoder" "setArgumentTable:atStages:") (table stages)
  "bind argument table TABLE to STAGES, propagating its slots to descriptor bindings"
  (:cost :bind)
  (:inputs ("MTL4ArgumentTable" "setTexture:atIndex:")
           ("MTL4ArgumentTable" "setSamplerState:atIndex:"))
  (setf (gs descriptor-set 0 handle) table)
  (let ((s (mtl-arg-index table)))
    (dotimes (b 21)
      (let* ((e (+ (* s 21) b))
             (kind (aref (mtlm-arg-type mtl) e)))
        (cond ((= kind 0) (setf (gs descriptor b bound) 0))
              ((= kind 1)
               (gfx-descriptor gfx b (gfx-code descriptor-type combined-image-sampler)
                               (aref (mtlm-arg-texture mtl) e)
                               (aref (mtlm-arg-sampler mtl) e)
                               0))
              ((= kind 2)
               (gfx-descriptor gfx b (gfx-code descriptor-type sampler)
                               0 (aref (mtlm-arg-sampler mtl) e) 0))
              ((= kind 3)
               (gfx-descriptor gfx b (gfx-code descriptor-type storage-buffer)
                               (aref (mtlm-arg-buffer mtl) e) 0 0)))))))

;;; ---- residency (MTLResidencySet on MTL4CommandBuffer and MTL4CommandQueue) -------------------------

(defmtl ("MTLResidencySet" "addAllocation:") (alloc)
  (:cost :other)
  (let ((n (mtlm-residency-count mtl)))
    (when (< n (mtl-residency-capacity))
      (setf (aref (mtlm-residency-sets mtl) n) alloc
            (mtlm-residency-count mtl) (+ n 1))))
  nil)

(defmtl ("MTLResidencySet" "commit") ()
  (:cost :other)
  nil)

(defmtl ("MTL4CommandBuffer" "useResidencySet:") (rset)
  "attach MTLResidencySet to a Metal 4 command buffer"
  (:cost :bind)
  (:inputs ("MTLResidencySet" "addAllocation:") ("MTLResidencySet" "commit"))
  (let ((n (mtlm-residency-count mtl)))
    (when (< n (mtl-residency-capacity))
      (setf (aref (mtlm-residency-sets mtl) n) rset
            (mtlm-residency-count mtl) (+ n 1))))
  nil)

(defmtl ("MTL4CommandQueue" "addResidencySet:") (rset)
  "attach MTLResidencySet to a Metal 4 command queue"
  (:cost :bind)
  (:inputs ("MTLResidencySet" "addAllocation:") ("MTLResidencySet" "commit"))
  (let ((n (mtlm-residency-count mtl)))
    (when (< n (mtl-residency-capacity))
      (setf (aref (mtlm-residency-sets mtl) n) rset
            (mtlm-residency-count mtl) (+ n 1))))
  nil)

;;; ---- draws & compute dispatches --------------------------------------------------------------------

(defmtl ("MTL4RenderCommandEncoder" "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:")
    (ptype vstart vcount icount base-inst)
  (:cost :draw)
  (setf (gs primitive topology) (mtl->gfx topology ptype))
  (gfx-draw gfx (gfx-code draw-kind direct)
            (ldb (byte 32 0) vcount) (ldb (byte 32 0) icount)
            (ldb (byte 32 0) vstart) 0 (ldb (byte 32 0) base-inst)))

(defmtl ("MTL4RenderCommandEncoder"
         "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferLength:instanceCount:baseVertex:baseInstance:")
    (ptype icount itype ibuf ilen inst-count base-vtx base-inst)
  (:cost :draw)
  (setf (gs primitive topology) (mtl->gfx topology ptype)
        (gs index buffer) ibuf
        (gs index offset) 0
        (gs index size) ilen
        (gs index type) (mtl->gfx index-type itype))
  (gfx-draw gfx (gfx-code draw-kind indexed)
            (ldb (byte 32 0) icount) (ldb (byte 32 0) inst-count)
            0 (sext 32 base-vtx) (ldb (byte 32 0) base-inst)))

(defmtl ("MTL4RenderCommandEncoder" "drawPrimitives:indirectBuffer:") (ptype ibuf)
  (:cost :draw)
  (setf (gs primitive topology) (mtl->gfx topology ptype))
  (gfx-draw-indirect gfx (gfx-code draw-kind indirect) ibuf 0 1 16))

(defmtl ("MTL4RenderCommandEncoder"
         "drawIndexedPrimitives:indexType:indexBuffer:indexBufferLength:indirectBuffer:")
    (ptype itype ibuf ilen indirect-buf)
  (:cost :draw)
  (setf (gs primitive topology) (mtl->gfx topology ptype)
        (gs index buffer) ibuf
        (gs index offset) 0
        (gs index size) ilen
        (gs index type) (mtl->gfx index-type itype))
  (gfx-draw-indirect gfx (gfx-code draw-kind indexed-indirect) indirect-buf 0 1 20))

(defmtl ("MTL4ComputeCommandEncoder" "dispatchThreadgroups:threadsPerThreadgroup:") (groups tpt)
  (:cost :draw)
  (declare (ignore groups tpt))
  nil)

(defmtl ("MTL4ComputeCommandEncoder" "dispatchThreads:threadsPerThreadgroup:") (threads tpt)
  (:cost :draw)
  (declare (ignore threads tpt))
  nil)

;;; ---- object creation -------------------------------------------------------------------------------

(defmtl ("MTLDevice" "newLibraryWithData:error:") (data err)
  "load a binary Metal IR (metallib / AIR) library from memory"
  (:cost :create)
  (logior #x51B0000000 (mtl-in data :size)))

(defmtl ("MTLDevice" "newSamplerStateWithDescriptor:") (desc)
  (:cost :create)
  (logior #x5A00000000 (ash (mtl-in desc :mag-filter) 8)
          (ash (mtl-in desc :min-filter) 4)
          (mtl-in desc :s-address-mode)))

(defmtl ("MTLDevice" "newTextureWithDescriptor:") (desc)
  (:cost :create)
  (logior #x7E00000000 (ash (mtl-in desc :texture-type) 16)
          (mtl-in desc :pixel-format)))
