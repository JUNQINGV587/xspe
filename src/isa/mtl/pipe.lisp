;;;; pipe.lisp - Metal split state objects: MTLRenderPipelineState vs MTLDepthStencilState.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Unlike Vulkan's monolithic VkPipeline, Metal separates depth-stencil
;;;; state (MTLDepthStencilState) from the render pipeline object
;;;; (MTLRenderPipelineState). Switching depth or stencil tests/ops binds a
;;;; lightweight MTLDepthStencilState without shader recompilation or a full
;;;; render pipeline switch.
;;;;
;;;; MTL-PIPELINE-BAKE records *MTL-PIPELINE-WRITES* (the fields baked into
;;;; MTLRenderPipelineState); MTL-DEPTH-STENCIL-BAKE records
;;;; *MTL-DEPTH-STENCIL-WRITES* (the fields baked into MTLDepthStencilState,
;;;; leaving stencil reference values dynamic). Binding each applies ONLY its
;;;; own field set into GFX.

(in-package :isa.mtl)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *mtl-pipeline-writes* nil "the (group field) pairs MTL-PIPELINE-BAKE assigns")
  (defvar *mtl-depth-stencil-writes* nil "the (group field) pairs MTL-DEPTH-STENCIL-BAKE assigns"))

(defmacro define-mtl-pipeline-bake (name params &body body)
  `(progn
     (eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *mtl-pipeline-writes* (gfx-collect-writes ',body)))
     (defun ,name ,params ,@body)))

(defmacro define-mtl-depth-stencil-bake (name params &body body)
  `(progn
     (eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *mtl-depth-stencil-writes* (gfx-collect-writes ',body)))
     (defun ,name ,params ,@body)))

(define-mtl-pipeline-bake mtl-pipeline-bake (mtl desc)
  "Bake a new MTLRenderPipelineState from MtlRenderPipelineDesc at DESC -> handle (1-based), or 0 when full"
  (declare (type mtl-model mtl) (type (unsigned-byte 64) desc))
  (let ((k (mtlm-pipe-count mtl)))
    (when (>= k (mtl-pipeline-capacity))
      (return-from mtl-pipeline-bake 0))
    (setf (mtlm-pipe-count mtl) (+ k 1))
    (let ((gfx (aref (mtlm-pipes mtl) k))
          (m (mtlm-arena mtl)))
      ;; shaders
      (setf (gs program (gfx-code shade-stage vertex) identity) (mtl-read m MtlRenderPipelineDesc desc :vertex-function)
            (gs program (gfx-code shade-stage fragment) identity) (mtl-read m MtlRenderPipelineDesc desc :fragment-function))
      ;; vertex descriptor: layouts + attributes
      (let ((layouts (mtl-read m MtlRenderPipelineDesc desc :vertex-layouts))
            (nlay (mtl-read m MtlRenderPipelineDesc desc :vertex-layout-count))
            (attrs (mtl-read m MtlRenderPipelineDesc desc :vertex-attrs))
            (nattr (mtl-read m MtlRenderPipelineDesc desc :vertex-attr-count))
            (n 0))
        (dotimes (i nlay)
          (let* ((d (mtl-elt MtlVertexLayoutDesc layouts i))
                 (b (mtl-read m MtlVertexLayoutDesc d :binding)))
            (setf (gs vertex-binding b stride) (ldb (byte 32 0) (mtl-read m MtlVertexLayoutDesc d :stride))
                  (gs vertex-binding b input-rate)
                  (mtl->gfx input-rate (mtl-read m MtlVertexLayoutDesc d :step-function))
                  (gs vertex-binding b divisor) (ldb (byte 32 0) (mtl-read m MtlVertexLayoutDesc d :step-rate)))
            (setq n (max n (+ b 1)))))
        (setf (gs vertex-binding count) n)
        (dotimes (l 16)
          (setf (gs vertex-attribute l enable) 0))
        (dotimes (i nattr)
          (let* ((d (mtl-elt MtlVertexAttrDesc attrs i))
                 (l (mtl-read m MtlVertexAttrDesc d :location)))
            (setf (gs vertex-attribute l enable) 1
                  (gs vertex-attribute l binding) (ldb (byte 8 0) (mtl-read m MtlVertexAttrDesc d :buffer-index))
                  (gs vertex-attribute l format) (mtl-read m MtlVertexAttrDesc d :format)
                  (gs vertex-attribute l offset) (ldb (byte 32 0) (mtl-read m MtlVertexAttrDesc d :offset))))))
      ;; topology class (unspecified defaults to triangle-list)
      (let ((tc (mtl-read m MtlRenderPipelineDesc desc :input-primitive-topology)))
        (setf (gs primitive topology)
              (cond ((= tc (mtl-value MTLPrimitiveTopologyClassPoint)) (gfx-code topology point-list))
                    ((= tc (mtl-value MTLPrimitiveTopologyClassLine)) (gfx-code topology line-list))
                    (t (gfx-code topology triangle-list)))))
      ;; rasterization enable + multisampling
      (setf (gs raster discard) (- 1 (mtl-bool (mtl-read m MtlRenderPipelineDesc desc :rasterization-enabled)))
            (gs multisample samples) (ldb (byte 8 0) (max 1 (mtl-read m MtlRenderPipelineDesc desc :raster-sample-count)))
            (gs multisample alpha-to-coverage)
            (mtl-bool (mtl-read m MtlRenderPipelineDesc desc :alpha-to-coverage-enabled))
            (gs multisample alpha-to-one)
            (mtl-bool (mtl-read m MtlRenderPipelineDesc desc :alpha-to-one-enabled)))
      ;; colour attachments: formats and blend states
      (let ((natt (mtl-read m MtlRenderPipelineDesc desc :color-attachment-count))
            (atts (mtl-read m MtlRenderPipelineDesc desc :color-attachments)))
        (setf (gs color-target count) natt
              (gs blend count) natt)
        (dotimes (c natt)
          (let ((p (mtl-elt MtlColorAttachmentPipelineDesc atts c)))
            (setf (gs color-target c format) (ldb (byte 32 0) (mtl-read m MtlColorAttachmentPipelineDesc p :pixel-format))
                  (gs blend c enable) (mtl-bool (mtl-read m MtlColorAttachmentPipelineDesc p :blending-enabled))
                  (gs blend c src-color)
                  (mtl->gfx blend-factor (mtl-read m MtlColorAttachmentPipelineDesc p :source-rgb-blend-factor))
                  (gs blend c dst-color)
                  (mtl->gfx blend-factor (mtl-read m MtlColorAttachmentPipelineDesc p :destination-rgb-blend-factor))
                  (gs blend c color-op)
                  (mtl->gfx blend-op (mtl-read m MtlColorAttachmentPipelineDesc p :rgb-blend-operation))
                  (gs blend c src-alpha)
                  (mtl->gfx blend-factor (mtl-read m MtlColorAttachmentPipelineDesc p :source-alpha-blend-factor))
                  (gs blend c dst-alpha)
                  (mtl->gfx blend-factor (mtl-read m MtlColorAttachmentPipelineDesc p :destination-alpha-blend-factor))
                  (gs blend c alpha-op)
                  (mtl->gfx blend-op (mtl-read m MtlColorAttachmentPipelineDesc p :alpha-blend-operation))
                  (gs blend c write-mask)
                  (mtl->gfx-write-mask (mtl-read m MtlColorAttachmentPipelineDesc p :write-mask))
                  (gs blend c write-enable)
                  (mtl-bool (mtl-read m MtlColorAttachmentPipelineDesc p :write-enabled))))))
      ;; depth/stencil attachment pixel formats
      (setf (gs depth-target format)
            (ldb (byte 32 0) (mtl-read m MtlRenderPipelineDesc desc :depth-attachment-pixel-format))
            (gs depth-target stencil-format)
            (ldb (byte 32 0) (mtl-read m MtlRenderPipelineDesc desc :stencil-attachment-pixel-format)))
      (+ k 1))))

(define-mtl-depth-stencil-bake mtl-depth-stencil-bake (mtl desc)
  "Bake a new MTLDepthStencilState from MtlDepthStencilDesc at DESC -> handle (1-based), or 0 when full"
  (declare (type mtl-model mtl) (type (unsigned-byte 64) desc))
  (let ((k (mtlm-ds-count mtl)))
    (when (>= k (mtl-ds-capacity))
      (return-from mtl-depth-stencil-bake 0))
    (setf (mtlm-ds-count mtl) (+ k 1))
    (let ((gfx (aref (mtlm-ds-states mtl) k))
          (m (mtlm-arena mtl)))
      (setf (gs depth test) (mtl-bool (mtl-read m MtlDepthStencilDesc desc :depth-test-enabled))
            (gs depth write) (mtl-bool (mtl-read m MtlDepthStencilDesc desc :depth-write-enabled))
            (gs depth compare) (mtl->gfx compare-op (mtl-read m MtlDepthStencilDesc desc :depth-compare-function))
            (gs stencil test) (mtl-bool (mtl-read m MtlDepthStencilDesc desc :stencil-test-enabled)))
      (dotimes (f 2)
        (let ((s (if (= f 0)
                     (mtl-read m MtlDepthStencilDesc desc :front-face-stencil)
                     (mtl-read m MtlDepthStencilDesc desc :back-face-stencil))))
          (setf (gs stencil-face f fail-op)
                (mtl->gfx stencil-op (mtl-read m MtlStencilDesc s :stencil-failure-operation))
                (gs stencil-face f pass-op)
                (mtl->gfx stencil-op (mtl-read m MtlStencilDesc s :depth-stencil-pass-operation))
                (gs stencil-face f depth-fail-op)
                (mtl->gfx stencil-op (mtl-read m MtlStencilDesc s :depth-failure-operation))
                (gs stencil-face f compare)
                (mtl->gfx compare-op (mtl-read m MtlStencilDesc s :stencil-compare-function))
                (gs stencil-face f compare-mask) (mtl-read m MtlStencilDesc s :read-mask)
                (gs stencil-face f write-mask) (mtl-read m MtlStencilDesc s :write-mask))))
      (+ k 1))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun mtl-copy-field-form (f src dst)
    (let ((acc (gfx-sym 'gfx (gff-slot f))))
      (if (and (gff-index f) (not (gff-count f)))
          `(dotimes (i ,(gff-index f))
             (setf (aref (,acc ,dst) i) (aref (,acc ,src) i)))
          `(setf (,acc ,dst) (,acc ,src)))))

  (defun mtl-fields-from-writes (writes)
    (remove-if-not
     (lambda (f)
       (member (list (symbol-name (gff-group f)) (symbol-name (gff-name f)))
               (mapcar (lambda (w) (mapcar #'symbol-name w)) writes)
               :test #'equal))
     *gfx-fields*)))

(defmacro define-mtl-pipeline-apply ()
  `(defun mtl-pipeline-apply (mtl handle)
     "Bind MTLRenderPipelineState HANDLE: copies only *MTL-PIPELINE-WRITES* into GFX"
     (declare (type mtl-model mtl) (type (unsigned-byte 64) handle))
     (when (and (> handle 0) (<= handle (mtlm-pipe-count mtl)))
       (let ((src (aref (mtlm-pipes mtl) (- handle 1)))
             (gfx (mtlm-gfx mtl)))
         ,@(mapcar (lambda (f) (mtl-copy-field-form f 'src 'gfx))
                   (mtl-fields-from-writes *mtl-pipeline-writes*))))
     nil))

(defmacro define-mtl-depth-stencil-apply ()
  `(defun mtl-depth-stencil-apply (mtl handle)
     "Bind MTLDepthStencilState HANDLE: copies only *MTL-DEPTH-STENCIL-WRITES* into GFX"
     (declare (type mtl-model mtl) (type (unsigned-byte 64) handle))
     (when (and (> handle 0) (<= handle (mtlm-ds-count mtl)))
       (let ((src (aref (mtlm-ds-states mtl) (- handle 1)))
             (gfx (mtlm-gfx mtl)))
         ,@(mapcar (lambda (f) (mtl-copy-field-form f 'src 'gfx))
                   (mtl-fields-from-writes *mtl-depth-stencil-writes*))))
     nil))

(define-mtl-pipeline-apply)
(define-mtl-depth-stencil-apply)

(defmtl ("MTLDevice" "newRenderPipelineStateWithDescriptor:error:") (desc err)
  (:cost :create)
  (mtl-pipeline-bake mtl desc))

(defmtl ("MTL4RenderCommandEncoder" "setRenderPipelineState:") (pipeline)
  (:cost :pipeline)
  (setf (gs pipeline handle) pipeline)
  (mtl-pipeline-apply mtl pipeline))

(defmtl ("MTLDevice" "newDepthStencilStateWithDescriptor:") (desc)
  (:cost :ds-create)
  (mtl-depth-stencil-bake mtl desc))

(defmtl ("MTL4RenderCommandEncoder" "setDepthStencilState:") (ds)
  (:cost :depth-stencil)
  (setf (mtlm-ds-handle mtl) ds)
  (mtl-depth-stencil-apply mtl ds))
