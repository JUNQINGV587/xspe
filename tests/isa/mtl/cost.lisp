;; Metal 4 cost model: command classes, state-change planning (split
;; MTLDepthStencilState vs MTLRenderPipelineState), operation planning, and
;; format operation plans.

(in-package :isa.mtl)

(setq *print-pretty* nil)

(dolist (c '(("MTL4RenderCommandEncoder" "setViewports:count:")
             ("MTL4RenderCommandEncoder" "setCullMode:")
             ("MTL4RenderCommandEncoder" "setDepthStencilState:")
             ("MTL4RenderCommandEncoder" "setRenderPipelineState:")
             ("MTL4ArgumentTable" "setAddress:attributeStride:atIndex:")
             ("MTL4RenderCommandEncoder" "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:")
             ("MTL4CommandBuffer" "renderCommandEncoderWithDescriptor:")
             ("MTL4CommandEncoder" "endEncoding")
             ("MTLDevice" "newDepthStencilStateWithDescriptor:")
             ("MTLDevice" "newRenderPipelineStateWithDescriptor:error:")
             ("MTL4CommandBuffer" "useResidencySet:")
             ("MTL4CommandQueue" "addResidencySet:")))
  (format t "~A.~A ~S ~D~%" (first c) (second c)
          (mtl-cost-class (first c) (second c))
          (mtl-cost (first c) (second c))))

(defun plan (fields &rest keys)
  (format t "~S -> ~S~%" fields (apply #'mtl-state-change-plan fields keys)))

;; Dynamic encoder calls: viewport + cull mode + stencil reference
(plan '((viewport x) (viewport width) (raster cull-mode) (stencil-face reference)))

;; Depth/stencil state change uses :depth-stencil WITHOUT switching render pipeline!
(plan '((depth test) (depth compare)))
(plan '((depth test) (stencil-face pass-op)) :ds-cached nil)

;; Blend or shader change switches render pipeline (or compiles one)
(plan '((blend enable) (raster cull-mode)))
(plan '((program identity)) :pipeline-cached nil)

;; Vertex stride changes bind dynamically via MTL4ArgumentTable
(plan '((vertex-binding stride) (vertex-buffer buffer)))

;; Pass attachment changes force TBDR render pass restart
(plan '((attachment view) (pass width) (raster cull-mode)))

;; Uncovered fields fall into :shader-key (logic-op, alpha-test) or :data
(plan '((alpha-test enable) (logic-op enable)))

;; Cost hook override
(let ((*mtl-cost-hook* (lambda (p s cls d) (declare (ignore p s)) (if (eq cls :depth-stencil) 3 d))))
  (plan '((depth test) (depth write))))

;; Operation plans
(format t "draw direct -> ~S~%" (mtl-op-plan 'draw :kind (gfx-code draw-kind direct)))
(format t "draw indexed -> ~S~%" (mtl-op-plan 'draw :kind (gfx-code draw-kind indexed)))
(format t "residency plans -> ~S~%"
        (list (mtl-cost "MTL4CommandBuffer" "useResidencySet:")
              (mtl-cost "MTL4CommandQueue" "addResidencySet:")))

;; Format op plans
(format t "texel #x10085 -> ~S~%" (mtl-op-plan 'texel :format #x10085))
(format t "write-back z24s8 #x12102 -> ~S~%" (mtl-op-plan 'write-back :format #x12102 :use :depth))

;; mtl-op-case macro expansion
(format t "~S~%"
        (macroexpand-1 '(mtl-op-case draw (:kind 0)
                          (("MTL4RenderCommandEncoder" "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:") :direct)
                          (t :none))))

;; Native Metal M5 cost model (src/isa/mtl/cost/apple-m5.lisp)
(let ((m (find-cost-model 'apple-m5-metal)))
  (assert (and m (eq (costm-isa m) :mtl) (eq (costm-role m) :gpu)))
  (let ((fadd (cost-class-entry m :fadd))
        (hadd (cost-class-entry m :hadd))
        (bar (cost-class-entry m :barrier))
        (api (getf (costm-props m) :api-ns)))
    (assert (< (cost-rtp hadd) (cost-rtp fadd)))
    (assert (= (cost-lat fadd) 2))
    (assert (= (cost-rtp bar) 6.97))
    (assert (< (getf api :render-pso-dss-switch) (getf api :render-draw)))
    (format t "apple-m5-metal: arch ~A fadd-lat ~A hadd ~A barrier ~A draw-ns ~A switch-ns ~A~%"
            (getf (costm-props m) :arch)
            (cost-lat fadd) (cost-rtp hadd) (cost-rtp bar)
            (getf api :render-draw) (getf api :render-pso-dss-switch))))
