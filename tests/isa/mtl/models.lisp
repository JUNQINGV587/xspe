;; Metal Apple GPU family models (apple7..apple11): compile-time features and properties.
;; Golden: mtl_models.out.
(in-package :isa.mtl)

(setq *print-pretty* nil)
(dolist (m '(apple7 apple8 apple9 apple10 apple11))
  (let ((props (core::find-model m)))
    (format t "~(~A~): family=~(~A~) role=~(~A~) gfam=~D msaa=~D tex2d=~D samplers=~D~%"
            m (getf props :family) (getf props :role)
            (getf props :gpu-family) (getf props :max-sample-count)
            (getf props :max-texture-2d) (getf props :max-argument-samplers))))

(defun check-last-model ()
  (with-model (mtl)
    (list (model-has :metal4)
          (model-has :fp32-denormals)
          (feature-case (:fp32-denormals :has-denormals) (t :ftz)))))

(format t "with-model(mtl): ~S~%" (check-last-model))
(format t "apple7: metal4=~S bc=~S denorm=~S~%"
        (core::model-has-all 'apple7 '(:metal4))
        (core::model-has-all 'apple7 '(:bc-pixel-formats))
        (core::model-has-all 'apple7 '(:fp32-denormals)))
(format t "apple9: bc=~S int64-atomics=~S denorm=~S~%"
        (core::model-has-all 'apple9 '(:bc-pixel-formats))
        (core::model-has-all 'apple9 '(:int64-atomics))
        (core::model-has-all 'apple9 '(:fp32-denormals)))
(format t "apple10: msaa8x=~S tex32k=~S denorm=~S~%"
        (core::model-has-all 'apple10 '(:msaa-8x))
        (core::model-has-all 'apple10 '(:texture-32k))
        (core::model-has-all 'apple10 '(:fp32-denormals)))
(format t "apple11: denorm=~S rgb=~S~%"
        (core::model-has-all 'apple11 '(:fp32-denormals))
        (core::model-has-all 'apple11 '(:rgb-pixel-formats)))
