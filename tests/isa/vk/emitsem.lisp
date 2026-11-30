;; the emitter against the reference Vulkan (the DEFVK semantics): a state
;; made into a pipeline and bound again, and dynamic commands, must give the
;; state back (after tests/isa/vk/state.lisp)

(in-package :lps3.vk)

(setq *print-pretty* nil)

;; the baked fields where two states differ
(defmacro gfx-diff (x y)
  (let ((d (gensym "D")))
    `(let ((,d nil))
       ,@(mapcar (lambda (f)
                   (let ((acc (gfx-sym 'gfx (gff-slot f))))
                     `(unless (equalp (,acc ,x) (,acc ,y))
                        (push ',(list (gff-group f) (gff-name f)) ,d))))
                 (gfx-baked-fields))
       (nreverse ,d))))

(defvar *m* (make-vk-model))
(defvar *a* (vkm-arena *m*))
(vka-init *a*)
(setq *vk-reference-model* *m*)

(defvar *want* (make-gfx))
(set-up-state *want*)

;; state -> pipeline -> bound state: everything baked comes back
(let ((p (vk-emit-graphics-pipeline *a* 1 2 *want* 0)))
  (format t "pipeline ~D~%" p)
  (vk-emit-bind-pipeline *a* 7 p)
  (format t "differ after bind: ~S~%" (gfx-diff (vkm-gfx *m*) *want*))
  (format t "snapshot differs: ~S~%" (gfx-diff (aref (vkm-pipes *m*) (- p 1)) *want*)))

;; a pipeline with the depth test and cull mode dynamic keeps what commands set
(let* ((g (copy-gfx *want*))
       (p (vk-emit-graphics-pipeline *a* 1 2 g (logior (ash 1 (vk-dynamic-bit-of VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE))
                                                       (ash 1 (vk-dynamic-bit-of VK_DYNAMIC_STATE_CULL_MODE))))))
  (vk-emit-depth *a* 7 0 1 (gfx-code compare-op less-or-equal))
  (vk-emit-raster *a* 7 (gfx-code cull-mode none) (gfx-code front-face clockwise))
  (vk-emit-bind-pipeline *a* 7 p)
  (format t "dynamic kept: test ~D cull ~D; baked: write ~D face ~D~%" (gfx-depth-test (vkm-gfx *m*))
          (gfx-raster-cull-mode (vkm-gfx *m*)) (gfx-depth-write (vkm-gfx *m*)) (gfx-raster-front-face (vkm-gfx *m*)))
  (format t "differ: ~S~%" (gfx-diff (vkm-gfx *m*) *want*)))

;; dynamic commands from the emitter, through the semantics
(vk-emit-viewport *a* 7 2 1.0 2.0 3.0 4.0 0.25 0.75)
(vk-emit-blend-equation *a* 7 *want* 0)
(vk-emit-index-buffer *a* 7 #x1B 32 (gfx-code index-type uint8))
(let ((g (vkm-gfx *m*)))
  (format t "viewport2 ~X ~X; blend0 ~D ~D; index ~X ~D ~D~%"
          (f32-bits (aref (gfx-viewport-width g) 2)) (f32-bits (aref (gfx-viewport-max-depth g) 2))
          (aref (gfx-blend-src-color g) 0) (aref (gfx-blend-dst-color g) 0)
          (gfx-index-buffer g) (gfx-index-offset g) (gfx-index-type g)))
(vk-emit-begin-rendering *a* 7 *want* 1)
(vk-emit-draw-indexed *a* 7 12 1 0 -3 0)
(vk-emit-end-rendering *a* 7)
(let ((g (vkm-gfx *m*)))
  (format t "pass ~D clears ~D (aspects ~D) draws ~D count ~D offset ~D; views ~X ~X ~X~%"
          (gfx-pass-active g) (gfx-clear-serial g) (gfx-clear-aspects g) (gfx-draw-serial g) (gfx-draw-count g)
          (gfx-draw-vertex-offset g) (aref (gfx-attachment-view g) 0) (aref (gfx-attachment-view g) 1)
          (gfx-depth-attachment-view g)))
(format t "arena top ~D overflow ~D~%" (vka-top *a*) (vka-overflow *a*))
