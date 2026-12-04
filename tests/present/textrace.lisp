;; the textures of texgpu.lisp's frames against the reference device and
;; Vulkan, with VK_KHR_push_descriptor off (*VK-REFERENCE-OFF*): the planner
;; writes each draw's units to a set of the frame's pool and binds it
;; (VK-EMIT-DESCRIPTORS), with the views and samplers the model makes

(in-package :rsxvk)

(defvar *model* (make-vk-model))
(setq *present-arena* (vkm-arena *model*)
      *vk-reference-model* *model*
      *vk-reference-off* (list (isa.vk:vk-key-hash "VK_KHR_push_descriptor")))
(main)
(let ((g (vkm-gfx *model*)))
  (format t "push descriptors ~:[no~;yes~]: texture sets made ~D; model: draws ~D~%"
          (= (vk-on "VK_KHR_push_descriptor") 1) (isa.vk::vkm-set-count *model*) (gfx-draw-serial g)))
