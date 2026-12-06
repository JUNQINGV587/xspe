;; Metal 4 command semantics on the abstract graphics state: recorded trees,
;; commands applied to a reference model, split render pipeline vs
;; depth-stencil state baking/binding, TBDR render pass, and residency.

(in-package :isa.mtl)

(setq *print-pretty* nil)

(defun fl (x) (format nil "~8,'0X" (f32-bits x)))

;; Recorded trees and writes
(format t "~S~%" (mtl-sem-body "MTL4RenderCommandEncoder" "setCullMode:"))
(format t "~S~%" (mtl-sem-body "MTL4RenderCommandEncoder" "setStencilFrontReferenceValue:backReferenceValue:"))
(dolist (c '(("MTL4RenderCommandEncoder" "setViewports:count:")
             ("MTL4RenderCommandEncoder" "setFrontFacingWinding:")
             ("MTL4RenderCommandEncoder" "setTriangleFillMode:")
             ("MTL4ArgumentTable" "setAddress:attributeStride:atIndex:")
             ("MTL4RenderCommandEncoder" "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:")))
  (format t "~A.~A writes ~S~%" (first c) (second c) (mtl-writes (first c) (second c))))

;; Reversed MTLWinding and MTLColorWriteMask checks
(format t "winding ccw->~D cw->~D; write-mask #x5->~X #xF->~X~%"
        (gfx->mtl front-face (gfx-code front-face counter-clockwise))
        (gfx->mtl front-face (gfx-code front-face clockwise))
        (gfx->mtl-write-mask #x5)
        (gfx->mtl-write-mask #xF))
(format t "back mask #x8->~X #x7->~X~%"
        (mtl->gfx-write-mask #x8)
        (mtl->gfx-write-mask #x7))

;; defmodel hardware features
(format t "storage transient=~D gpu=~D cpu-gpu=~D prog-blend=~S residency=~S~%"
        (mtl-storage-mode-for-usage :transient)
        (mtl-storage-mode-for-usage :gpu-only)
        (mtl-storage-mode-for-usage :cpu-gpu)
        (mtl-programmable-blending-p)
        (mtl-residency-sets-p))

(defvar *m* (make-mtl-model))
(defvar *a* (mtlm-arena *m*))
(mtla-init *a*)
(defmacro st (&rest path) `(gfx-ref (mtlm-gfx *m*) ,@path))

;; Dynamic encoder state
(let ((vp (mtl-alloc *a* MTLViewport 2)))
  (mtl-set *a* MTLViewport vp :origin-x 0.0d0 :origin-y 0.0d0 :width 1280.0d0 :height 720.0d0
           :znear 0.0d0 :zfar 1.0d0)
  (mtl-set *a* MTLViewport (mtl-elt MTLViewport vp 1) :origin-x 16.0d0 :origin-y -8.5d0
           :width 64.0d0 :height 32.0d0 :zfar 0.5d0)
  (mtl/4-render-command-encoder-set-viewports-count *m* vp 2)
  (format t "vp0 ~A ~A ~A ~A ~A ~A; vp1 ~A ~A count ~D~%"
          (fl (st viewport 0 x)) (fl (st viewport 0 y)) (fl (st viewport 0 width))
          (fl (st viewport 0 height)) (fl (st viewport 0 min-depth)) (fl (st viewport 0 max-depth))
          (fl (st viewport 1 y)) (fl (st viewport 1 max-depth)) (st viewport count)))

(let ((sc (mtl-alloc *a* MTLScissorRect)))
  (mtl-set *a* MTLScissorRect sc :x 4 :y 7 :width 300 :height 200)
  (mtl/4-render-command-encoder-set-scissor-rects-count *m* sc 1)
  (format t "scissor ~D ~D ~D ~D~%" (st scissor 0 x) (st scissor 0 y) (st scissor 0 width) (st scissor 0 height)))

(mtl/4-render-command-encoder-set-cull-mode *m* (mtl-value MTLCullModeBack))
(mtl/4-render-command-encoder-set-front-facing-winding *m* (mtl-value MTLWindingClockwise))
(mtl/4-render-command-encoder-set-triangle-fill-mode *m* (mtl-value MTLTriangleFillModeLines))
(mtl/4-render-command-encoder-set-depth-clip-mode *m* (mtl-value MTLDepthClipModeClamp))
(mtl/4-render-command-encoder-set-depth-bias-slope-scale-clamp *m* 1.0 -0.5 0.25)
(mtl/4-render-command-encoder-set-blend-color-red-green-blue-alpha *m* 0.25 0.5 0.75 1.0)
(mtl/4-render-command-encoder-set-stencil-front-reference-value-back-reference-value *m* #x12 #x34)
(format t "cull ~D face ~D poly ~D clamp ~D clip ~D bias ~D blend ~A ~A ref ~X/~X~%"
        (st raster cull-mode) (st raster front-face) (st raster polygon-mode-front)
        (st raster depth-clamp) (st raster depth-clip) (st depth-bias enable)
        (fl (st blend-constant r)) (fl (st blend-constant a))
        (st stencil-face 0 reference) (st stencil-face 1 reference))

;; Argument tables and residency
(let ((tbl (mtl/device-new-argument-table-with-descriptor-error *m* 0 0)))
  (mtl/4-argument-table-set-address-attribute-stride-at-index *m* #xB000 24 1)
  (mtl/4-argument-table-set-texture-at-index *m* #x7E01 2)
  (mtl/4-argument-table-set-sampler-state-at-index *m* #x5A01 2)
  (mtl/4-render-command-encoder-set-argument-table-at-stages *m* tbl (mtl-value MTLRenderStageFragment))
  (format t "vb1 ~X stride ~D; desc2 bound ~D tex ~X smp ~X~%"
          (st vertex-buffer 1 buffer) (st vertex-binding 1 stride)
          (st descriptor 2 bound) (st descriptor 2 view) (st descriptor 2 sampler)))

(mtl/4-command-buffer-use-residency-set *m* #x8E51)
(format t "residency count ~D~%" (mtlm-residency-count *m*))

;; Render pass (TBDR load/store, storage modes, programmable blending readInPlace)
(let ((rp (mtl-alloc *a* MtlRenderPassDesc))
      (ca (mtl-alloc *a* MtlRenderPassColorDesc))
      (da (mtl-alloc *a* MtlRenderPassDepthDesc)))
  (mtl-set *a* MtlRenderPassColorDesc ca
           :texture #xA0 :load-action (mtl-value MTLLoadActionClear)
           :store-action (mtl-value MTLStoreActionStore)
           :storage-mode (mtl-storage-mode-for-usage :gpu-only)
           :read-in-place 1
           :clear-color.red 0.5d0 :clear-color.alpha 1.0d0)
  (mtl-set *a* MtlRenderPassDepthDesc da
           :texture #xD0 :load-action (mtl-value MTLLoadActionClear)
           :store-action (mtl-value MTLStoreActionDontCare)
           :storage-mode (mtl-storage-mode-for-usage :transient)
           :clear-depth 1.0d0)
  (mtl-set *a* MtlRenderPassDesc rp
           :render-target-width 1280 :render-target-height 720 :render-target-array-length 1
           :color-attachment-count 1 :color-attachments ca :depth-attachment da)
  (mtl/4-command-buffer-render-command-encoder-with-descriptor *m* rp)
  (format t "pass ~D ~Dx~D att0 ~X read ~D mode ~D depth ~X dmode ~D clears ~D aspects ~D~%"
          (st pass active) (st pass width) (st pass height)
          (st attachment 0 view) (st attachment 0 read) (aref (mtlm-color-storage-modes *m*) 0)
          (st depth-attachment view) (mtlm-depth-storage-mode *m*)
          (st clear serial) (st clear aspects)))

(mtl/4-render-command-encoder-draw-primitives-vertex-start-vertex-count-instance-count-base-instance
 *m* (mtl-value MTLPrimitiveTypeTriangleStrip) 0 3 1 0)
(mtl/4-render-command-encoder-draw-indexed-primitives-index-count-index-type-index-buffer-index-buffer-length-instance-count-base-vertex-base-instance
 *m* (mtl-value MTLPrimitiveTypeTriangle) 36 (mtl-value MTLIndexTypeUInt32) #x1DB 144 2 -4 1)
(format t "draws ~D kind ~D count ~D base-vtx ~D idx-type ~D~%"
        (st draw serial) (st draw kind) (st draw count) (st draw vertex-offset) (st index type))
(mtl/4-command-encoder-end-encoding *m*)
(format t "pass after endEncoding ~D~%" (st pass active))

;; Split pipeline vs depth-stencil state: changing depth-stencil leaves pipeline intact
(let ((pd (mtl-alloc *a* MtlRenderPipelineDesc))
      (atts (mtl-alloc *a* MtlColorAttachmentPipelineDesc))
      (ds1 (mtl-alloc *a* MtlDepthStencilDesc))
      (ds2 (mtl-alloc *a* MtlDepthStencilDesc)))
  (mtl-set *a* MtlColorAttachmentPipelineDesc atts
           :pixel-format (mtl-value MTLPixelFormatBGRA8Unorm)
           :blending-enabled 1
           :source-rgb-blend-factor (mtl-value MTLBlendFactorSourceAlpha)
           :destination-rgb-blend-factor (mtl-value MTLBlendFactorOneMinusSourceAlpha)
           :write-mask (mtl-value MTLColorWriteMaskRed MTLColorWriteMaskBlue)
           :write-enabled 1)
  (mtl-set *a* MtlRenderPipelineDesc pd
           :vertex-function #x51 :fragment-function #x52 :rasterization-enabled 1
           :color-attachment-count 1 :color-attachments atts
           :depth-attachment-pixel-format (mtl-value MTLPixelFormatDepth32Float))
  (mtl-set *a* MtlDepthStencilDesc ds1
           :depth-test-enabled 1 :depth-write-enabled 1
           :depth-compare-function (mtl-value MTLCompareFunctionLess))
  (mtl-set *a* MtlDepthStencilDesc ds2
           :depth-test-enabled 1 :depth-write-enabled 0
           :depth-compare-function (mtl-value MTLCompareFunctionGreaterEqual)
           :stencil-test-enabled 1
           :front-face-stencil.stencil-compare-function (mtl-value MTLCompareFunctionEqual)
           :front-face-stencil.read-mask #xF0 :front-face-stencil.write-mask #x0F)
  (let ((p (mtl/device-new-render-pipeline-state-with-descriptor-error *m* pd 0))
        (d1 (mtl/device-new-depth-stencil-state-with-descriptor *m* ds1))
        (d2 (mtl/device-new-depth-stencil-state-with-descriptor *m* ds2)))
    (mtl/4-render-command-encoder-set-render-pipeline-state *m* p)
    (mtl/4-render-command-encoder-set-depth-stencil-state *m* d1)
    (format t "after pipe+ds1: prog ~X/~X wmask ~X dtest ~D dwrite ~D dcmp ~D~%"
            (st program (gfx-code shade-stage vertex) identity) (st program (gfx-code shade-stage fragment) identity) (st blend 0 write-mask)
            (st depth test) (st depth write) (st depth compare))
    (mtl/4-render-command-encoder-set-depth-stencil-state *m* d2)
    (format t "after ds2: pipe ~D ds ~D prog ~X dtest ~D dwrite ~D dcmp ~D stest ~D fcmp ~D~%"
            (st pipeline handle) (mtlm-ds-handle *m*) (st program (gfx-code shade-stage vertex) identity)
            (st depth test) (st depth write) (st depth compare)
            (st stencil test) (st stencil-face 0 compare))))
