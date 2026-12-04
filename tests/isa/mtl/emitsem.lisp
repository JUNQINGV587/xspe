;; The Metal emitter against the reference Metal model (DEFMTL semantics):
;; pipeline + depth-stencil split state round-trip and dynamic commands
;; (loaded after tests/isa/mtl/state.lisp).

(in-package :isa.mtl)

(setq *print-pretty* nil)

(defmacro mtl-diff (x y writes)
  (let ((d (gensym "D")))
    `(let ((,d nil))
       ,@(mapcar (lambda (f)
                   (let ((acc (gfx-sym 'gfx (gff-slot f))))
                     `(unless (equalp (,acc ,x) (,acc ,y))
                        (push ',(list (gff-group f) (gff-name f)) ,d))))
                 (mtl-fields-from-writes (symbol-value writes)))
       (nreverse ,d))))

(defvar *m* (make-mtl-model))
(defvar *a* (mtlm-arena *m*))
(mtla-init *a*)
(setq *mtl-reference-model* *m*)

(defvar *want* (make-gfx))
(set-up-state *want*)

;; Bake + bind render pipeline and depth-stencil state independently
(let ((p (mtl-emit-render-pipeline *a* 1 *want*))
      (ds (mtl-emit-depth-stencil *a* 1 *want*)))
  (format t "pipeline ~D ds ~D~%" p ds)
  (mtl-emit-bind-pipeline *a* 7 p)
  (mtl-emit-bind-depth-stencil *a* 7 ds)
  (format t "pipe diff: ~S~%" (mtl-diff (mtlm-gfx *m*) *want* *mtl-pipeline-writes*))
  (format t "ds diff: ~S~%" (mtl-diff (mtlm-gfx *m*) *want* *mtl-depth-stencil-writes*)))

;; Dynamic encoder commands through the reference model
(mtl-emit-viewport *a* 7 1.0 2.0 3.0 4.0 0.25 0.75)
(mtl-emit-scissor *a* 7 8 16 32 64)
(mtl-emit-raster *a* 7 (gfx-code cull-mode front) (gfx-code front-face counter-clockwise))
(mtl-emit-fill-mode *a* 7 (gfx-code polygon-mode line))
(mtl-emit-depth-clip *a* 7 1)
(mtl-emit-stencil-reference *a* 7 #x11 #x22)
(mtl-emit-blend-constants *a* 7 0.25 0.5 0.75 1.0)
(let ((g (mtlm-gfx *m*)))
  (format t "vp0 ~X ~X; scissor ~D ~D; cull ~D face ~D poly ~D clamp ~D ref ~X/~X~%"
          (f32-bits (aref (gfx-viewport-width g) 0))
          (f32-bits (aref (gfx-viewport-max-depth g) 0))
          (aref (gfx-scissor-x g) 0) (aref (gfx-scissor-width g) 0)
          (gfx-raster-cull-mode g) (gfx-raster-front-face g)
          (gfx-raster-polygon-mode-front g) (gfx-raster-depth-clamp g)
          (aref (gfx-stencil-face-reference g) 0) (aref (gfx-stencil-face-reference g) 1)))

(let ((enc (mtl-emit-begin-rendering *a* 7 *want* 1)))
  (mtl-emit-vertex-buffer *a* #xA800000000 1 #xBEEF 32)
  (mtl-emit-draw-indexed *a* enc (gfx-code topology triangle-list) 12 (gfx-code index-type uint32) #xF00D 48 1 -3 0)
  (mtl-emit-end-rendering *a* enc))
(let ((g (mtlm-gfx *m*)))
  (format t "pass ~D clears ~D (aspects ~D) draws ~D count ~D offset ~D vb1 ~X stride ~D~%"
          (gfx-pass-active g) (gfx-clear-serial g) (gfx-clear-aspects g)
          (gfx-draw-serial g) (gfx-draw-count g) (gfx-draw-vertex-offset g)
          (aref (gfx-vertex-buffer-buffer g) 1) (aref (gfx-vertex-binding-stride g) 1)))
(format t "arena top ~D overflow ~D~%" (mtla-top *a*) (mtla-overflow *a*))
