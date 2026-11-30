;; RSX -> Vulkan, first end to end: the method table, its recorded semantics,
;; and for state changes made by a command buffer, the cheapest Vulkan
;; commands (vk-state-change-plan) (after util.lisp, with the Vulkan area)

(in-package :lps3.rsx)

;;; the method table
(let ((classes nil))
  (dolist (m *rsx-methods*) (pushnew (rmi-class m) classes :test #'string=))
  (dolist (c (sort classes #'string<))
    (let ((ms (remove c *rsx-methods* :key #'rmi-class :test-not #'string=)))
      (format t "~A: ~D methods, ~D addresses, ~D with semantics~%" c (length ms)
              (reduce #'+ (mapcar #'rmi-count ms)) (count-if #'rmi-fn ms)))))
(format t "at #xA6C: ~A; at #x1744: ~A; at #x1A24: ~A~%"
        (rsx-method-name-at #xA6C) (rsx-method-name-at #x1744) (rsx-method-name-at #x1A24))
(format t "~S~%" (rsx-sem-body 'NV4097_SET_DEPTH_FUNC))
(dolist (m '(NV4097_SET_DEPTH_FUNC NV4097_SET_CULL_FACE NV4097_SET_STENCIL_FUNC_REF
             NV4097_SET_BACK_STENCIL_FUNC_REF NV4097_SET_VIEWPORT_SCALE NV4097_SET_VERTEX_DATA_ARRAY_OFFSET
             NV4097_SET_SHADER_PROGRAM NV4097_CLEAR_SURFACE))
  (format t "~A writes ~(~A~)~%" m (rsx-writes m)))

;;; the format tables against the Vulkan registry
(dolist (table *rsx-vk-formats*)
  (let ((bad (remove-if (lambda (row) (eql (lps3.vk::vk-find-value (second row) nil) (third row))) (cdr table))))
    (format t "~(~A~): ~D rows, ~D wrong~{ ~A~}~%" (car table) (length (cdr table)) (length bad)
            (mapcar #'second bad))))

;;; plans per method
(defparameter *vk13*
  '("VK_DYNAMIC_STATE_VIEWPORT_WITH_COUNT" "VK_DYNAMIC_STATE_SCISSOR_WITH_COUNT" "VK_DYNAMIC_STATE_CULL_MODE"
    "VK_DYNAMIC_STATE_FRONT_FACE" "VK_DYNAMIC_STATE_PRIMITIVE_TOPOLOGY" "VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE"
    "VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE" "VK_DYNAMIC_STATE_DEPTH_COMPARE_OP"
    "VK_DYNAMIC_STATE_DEPTH_BOUNDS_TEST_ENABLE" "VK_DYNAMIC_STATE_DEPTH_BOUNDS"
    "VK_DYNAMIC_STATE_STENCIL_TEST_ENABLE" "VK_DYNAMIC_STATE_STENCIL_OP" "VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK"
    "VK_DYNAMIC_STATE_STENCIL_WRITE_MASK" "VK_DYNAMIC_STATE_STENCIL_REFERENCE" "VK_DYNAMIC_STATE_BLEND_CONSTANTS"
    "VK_DYNAMIC_STATE_LINE_WIDTH" "VK_DYNAMIC_STATE_DEPTH_BIAS" "VK_DYNAMIC_STATE_DEPTH_BIAS_ENABLE"
    "VK_DYNAMIC_STATE_PRIMITIVE_RESTART_ENABLE" "VK_DYNAMIC_STATE_VERTEX_INPUT_BINDING_STRIDE")
  "a Vulkan 1.3 pipeline with every core dynamic state")
(defparameter *eds3*
  (append *vk13* '("VK_DYNAMIC_STATE_COLOR_BLEND_ENABLE_EXT" "VK_DYNAMIC_STATE_COLOR_BLEND_EQUATION_EXT"
                   "VK_DYNAMIC_STATE_COLOR_WRITE_MASK_EXT" "VK_DYNAMIC_STATE_POLYGON_MODE_EXT"
                   "VK_DYNAMIC_STATE_LOGIC_OP_ENABLE_EXT" "VK_DYNAMIC_STATE_LOGIC_OP_EXT"
                   "VK_DYNAMIC_STATE_DEPTH_CLIP_ENABLE_EXT"
                   "VK_DYNAMIC_STATE_DEPTH_CLAMP_ENABLE_EXT" "VK_DYNAMIC_STATE_SAMPLE_MASK_EXT"))
  "the same with extended dynamic state 3 and friends")

(defun plan (fields)
  (let ((host (rsx-host-fields fields)))
    (format t "    1.3:  ~S~%    eds3: ~S~%" (lps3.vk:vk-state-change-plan host :dynamic *vk13*)
            (lps3.vk:vk-state-change-plan host :dynamic *eds3*
                                          :commands '("vkCmdSetPrimitiveRestartIndexEXT")))))

(format t "per method:~%")
(dolist (m '(NV4097_SET_DEPTH_FUNC NV4097_SET_CULL_FACE NV4097_SET_FRONT_POLYGON_MODE
             NV4097_SET_BLEND_FUNC_SFACTOR NV4097_SET_COLOR_MASK NV4097_SET_VIEWPORT_SCALE
             NV4097_SET_SCISSOR_HORIZONTAL NV4097_SET_STENCIL_FUNC_REF NV4097_SET_LINE_WIDTH
             NV4097_SET_RESTART_INDEX NV4097_SET_VERTEX_DATA_ARRAY_FORMAT NV4097_SET_VERTEX_DATA_ARRAY_OFFSET
             NV4097_SET_INDEX_ARRAY_DMA NV4097_SET_SHADER_PROGRAM NV4097_SET_ALPHA_FUNC))
  (format t "  ~A~%" m)
  (plan (rsx-writes m)))

;;; a frame: the fields that change between draws, and the plan for each
(defparameter *frame*
  (rsx-assemble
   #x1000
   `((NV4097_SET_CONTEXT_DMA_COLOR_A #xFEED0000 #xFEED0000)
     (NV4097_SET_SURFACE_CLIP_HORIZONTAL ,(ash 1280 16) ,(ash 720 16) #x148 5120 0 #x00400000)
     (NV4097_SET_SURFACE_COLOR_TARGET 1)
     (NV4097_SET_VIEWPORT_HORIZONTAL ,(ash 4096 16) ,(ash 4096 16))
     (NV4097_SET_SCISSOR_HORIZONTAL ,(ash 4096 16) ,(ash 4096 16))
     (NV4097_SET_VIEWPORT_OFFSET 640.0 360.0 0.5 0.0 640.0 -360.0 0.5 0.0)
     (NV4097_SET_DEPTH_FUNC #x203 1 1)
     (NV4097_SET_VERTEX_DATA_ARRAY_OFFSET #x00100000 #x00100010)
     (NV4097_SET_VERTEX_DATA_ARRAY_FORMAT #x1832 #x1844)
     (NV4097_SET_SHADER_PROGRAM #x00200001)
     (NV4097_SET_BEGIN_END 5) (NV4097_DRAW_ARRAYS ,(ash 2 24)) (NV4097_SET_BEGIN_END 0)
     ;; depth function and culling
     (NV4097_SET_DEPTH_FUNC #x201)
     (NV4097_SET_CULL_FACE #x405 #x900) (NV4097_SET_CULL_FACE_ENABLE 1)
     (NV4097_SET_BEGIN_END 5) (NV4097_DRAW_ARRAYS ,(ash 2 24)) (NV4097_SET_BEGIN_END 0)
     ;; alpha blending without writing alpha
     (NV4097_SET_BLEND_ENABLE 1 #x03020302 #x03030303)
     (NV4097_SET_COLOR_MASK #x00010101)
     (NV4097_SET_BEGIN_END 5) (NV4097_DRAW_ARRAYS ,(ash 2 24)) (NV4097_SET_BEGIN_END 0)
     ;; a smaller viewport, scissored
     (NV4097_SET_VIEWPORT_OFFSET 320.0 180.0 0.5 0.0 320.0 -180.0 0.5 0.0)
     (NV4097_SET_SCISSOR_HORIZONTAL ,(ash 640 16) ,(ash 360 16))
     (NV4097_SET_BEGIN_END 5) (NV4097_DRAW_ARRAYS ,(ash 2 24)) (NV4097_SET_BEGIN_END 0)
     ;; another mesh: new vertex arrays, indexed strip
     (NV4097_SET_VERTEX_DATA_ARRAY_OFFSET #x00180000 #x00180010)
     (NV4097_SET_INDEX_ARRAY_ADDRESS #x00300000 #x10)
     (NV4097_SET_BEGIN_END 6) (NV4097_DRAW_INDEX_ARRAY ,(ash 5 24)) (NV4097_SET_BEGIN_END 0)
     ;; alpha test: no Vulkan state, the fragment shader's
     (NV4097_SET_ALPHA_TEST_ENABLE 1 #x204 #x80)
     (NV4097_SET_BEGIN_END 6) (NV4097_DRAW_INDEX_ARRAY ,(ash 5 24)) (NV4097_SET_BEGIN_END 0)
     ;; another fragment program and the stencil reference
     (NV4097_SET_SHADER_PROGRAM #x00200101)
     (NV4097_SET_STENCIL_FUNC_REF 3)
     (NV4097_SET_BEGIN_END 6) (NV4097_DRAW_INDEX_ARRAY ,(ash 5 24)) (NV4097_SET_BEGIN_END 0)
     ;; another colour surface: the rendering restarts; a restart index
     (NV4097_SET_SURFACE_COLOR_AOFFSET #x00800000)
     (NV4097_SET_RESTART_INDEX_ENABLE 1 #xFFF0)
     (NV4097_SET_BEGIN_END 6) (NV4097_DRAW_INDEX_ARRAY ,(ash 5 24)) (NV4097_SET_BEGIN_END 0))))

(defvar *rsx* (new-rsx))
(load-commands #x1000 *frame*)
(set-put (+ #x1000 (* 4 (length *frame*))))

(format t "a frame:~%")
(let ((last nil) (draws 0))
  (loop
    (rsx-run *rsx* 1)
    (let ((g (rsx-gfx *rsx*)))
      (unless (= (gfx-draw-serial g) draws)
        (setq draws (gfx-draw-serial g))
        (let ((now (snapshot g)))
          (if last
              (let ((fields (remove-if (lambda (f) (gff-event (gfx-find-field (first f) (second f))))
                                       (changed-fields now last))))
                (format t "  draw ~D changes ~(~A~)~%" draws fields)
                (plan fields))
              (format t "  draw ~D: the first, a new pipeline~%" draws))
          (setq last now))))
    (unless (= (rsx-status *rsx*) +rsx-limit+) (return))))
(run *rsx*)
