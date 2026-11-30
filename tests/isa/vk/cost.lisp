;; the cost model: command classes, costs, and plans for state changes

(in-package :lps3.vk)

(setq *print-pretty* nil)
(dolist (c '(vkCmdSetViewport vkCmdSetDepthTestEnable vkCmdBindVertexBuffers vkCmdDraw vkCmdClearAttachments
             vkCmdBindPipeline vkCmdBeginRendering vkCreateGraphicsPipelines vkCmdSetCullModeEXT))
  (format t "~A ~S ~D~%" c (vk-cost-class c) (vk-cost c)))

(defun plan (fields &rest keys)
  (format t "~S -> ~S~%" fields (apply #'vk-state-change-plan fields keys)))

;; depth test and cull mode change; the pipeline has them dynamic: two cheap commands
(plan '((depth test) (raster cull-mode))
      :dynamic '("VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE" "VK_DYNAMIC_STATE_CULL_MODE"))
;; the same with only the depth test dynamic: a pipeline switch, or a new pipeline
(plan '((depth test) (raster cull-mode)) :dynamic '("VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE"))
(plan '((depth test) (raster cull-mode)) :dynamic '("VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE") :pipeline-cached nil)
;; a whole viewport, with its count: one command covers every field
(plan '((viewport count) (viewport x) (viewport width) (viewport max-depth))
      :dynamic '("VK_DYNAMIC_STATE_VIEWPORT" "VK_DYNAMIC_STATE_VIEWPORT_WITH_COUNT"))
;; bindings are never baked
(plan '((index buffer) (index type) (vertex-buffer offset)))
;; the stride is a binding's only with VERTEX_INPUT_BINDING_STRIDE
(plan '((vertex-binding stride)) :dynamic '("VK_DYNAMIC_STATE_VERTEX_INPUT_BINDING_STRIDE"))
;; a hook that makes pipeline switches cheap (a driver with fast state blocks)
(let ((*vk-cost-hook* (lambda (c class cost) (declare (ignore c)) (if (eq class :pipeline) 2 cost))))
  (plan '((depth test) (raster cull-mode)) :dynamic '("VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE")))
;; which commands can write a field
(format t "~S~%" (vk-field-writers 'raster 'polygon-mode-front))
(format t "~S~%" (vk-field-writers 'vertex-binding 'stride))
;; a state command outside every dynamic state: only when the device has it
(plan '((primitive restart-index)))
(plan '((primitive restart-index)) :commands '("vkCmdSetPrimitiveRestartIndexEXT"))
;; fields only vkCmdBeginRendering sets: the rendering restarts
(plan '((attachment view) (pass width) (depth test)) :dynamic '("VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE"))
;; fields no Vulkan object holds: the shader key (a pipeline), or the data
(plan '((alpha-test enable) (alpha-test reference) (raster shade-model) (raster point-size)))
(plan '((alpha-test compare)) :pipeline-cached nil)
(format t "~S~%" *vk-pipeline-writes*)
