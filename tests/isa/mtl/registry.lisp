;; Generated Metal SDK registry tables: enums, bitmasks, types, structs,
;; descriptors, commands, formats, and LP64 layouts (golden: mtl_registry.out).
(in-package :isa.mtl)

(setq *print-pretty* nil)
(format t "RGBA8Unorm ~D Depth32Float_Stencil8 ~D ASTC_4x4_LDR ~D~%"
        (mtl-value MTLPixelFormatRGBA8Unorm)
        (mtl-value MTLPixelFormatDepth32Float_Stencil8)
        (mtl-value MTLPixelFormatASTC_4x4_LDR))
(format t "StoragePrivate ~X ColorWriteMaskAll ~X ShaderRead|RenderTarget ~X~%"
        (mtl-value MTLResourceStorageModePrivate)
        (mtl-value MTLColorWriteMaskAll)
        (mtl-value MTLTextureUsageShaderRead MTLTextureUsageRenderTarget))
(format t "FamilyApple7 ~D FamilyMetal4 ~D 4BlendEnabled ~D~%"
        (mtl-value MTLGPUFamilyApple7)
        (mtl-value MTLGPUFamilyMetal4)
        (mtl-value MTL4BlendStateEnabled))

(dolist (n '("MTLViewport" "MTLPixelFormat" "MTLResourceOptions" "MTLDevice" "NSUInteger" "MTL4BufferRange"))
  (let ((ty (mtl-find-type n)))
    (format t "~A: ~A ~S ~S~%" n (mtlt-name ty) (mtlt-kind ty) (mtlt-base ty))))

(format t "MTLViewport ~D, znear at ~D; MTL4BufferRange ~D, length at ~D; MTLTextureSwizzleChannels ~D~%"
        (mtl-sizeof MTLViewport) (mtl-offsetof MTLViewport :znear)
        (mtl-sizeof MTL4BufferRange) (mtl-offsetof MTL4BufferRange :length)
        (mtl-sizeof MTLTextureSwizzleChannels))

(let ((d (mtl-find-descriptor "MTL4RenderPipelineDescriptor")))
  (format t "~A super ~A props ~D~%" (mtld-name d) (mtld-super d) (length (mtld-props d))))

(let ((c (mtl-find-command "MTL4RenderCommandEncoder" "setViewport:")))
  (format t "~A ~A -> ~A (~D params)~%" (mtlc-proto c) (mtlc-selector c)
          (mtlc-result c) (length (mtlc-params c))))

(let ((f (mtl-find-format "MTLPixelFormatDepth24Unorm_Stencil8"))
      (f2 (mtl-find-format "MTLPixelFormatDepth32Float_Stencil8")))
  (format t "Depth24_S8 ~S; Depth32F_S8 ~S~%"
          (getf (cdr f) :families) (getf (cdr f2) :families)))

(let ((s 0) (e 0) (b 0) (h 0))
  (dolist (ty *mtl-type-list*)
    (case (mtlt-kind ty)
      (:struct (incf s))
      (:enum (incf e))
      (:bitmask (incf b))
      (:handle (incf h))))
  (format t "~D structs ~D enums ~D bitmasks ~D handles ~D descriptors ~D commands ~D formats~%"
          s e b h (length *mtl-descriptor-list*) (length *mtl-command-list*) (length *mtl-formats*)))
