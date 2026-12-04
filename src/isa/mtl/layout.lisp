;;;; layout.lisp - flat LP64 C bridge structs for Metal Objective-C descriptors.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Metal API descriptors in gen/structs.lisp are Objective-C classes
;;;; (MTL4RenderPassDescriptor, MTLRenderPipelineDescriptor, etc.) rather
;;;; than C structs. The emitter builds flat C value structs in the arena
;;;; using these :desc definitions and passes their addresses across the
;;;; host boundary, where the Objective-C resolute populates the Metal
;;;; descriptors.
;;;;
;;;; Each :desc struct uses the exact same LP64 layout engine as :struct in
;;;; registry.lisp, while tests/isa/mtl/layout.lisp checks only :struct
;;;; entries against <Metal/Metal.h>.

(in-package :isa.mtl)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *mtl-desc-structs* nil "every flat bridge descriptor struct name, newest first"))

(defmacro mtl-desc-struct (name &rest members)
  `(eval-when (:compile-toplevel :load-toplevel :execute)
     (mtl-add-type (make-mtl-type :name ,name :kind :desc
                                  :members (mapcar #'mtl-parse-member ',members)))
     (pushnew ,name *mtl-desc-structs* :test #'string=)
     nil))

(mtl-desc-struct "MtlRenderPassColorDesc"
  ("texture" "uint64_t")
  ("level" "uint32_t")
  ("slice" "uint32_t")
  ("loadAction" "MTLLoadAction")
  ("storeAction" "MTLStoreAction")
  ("storageMode" "MTLStorageMode")
  ("readInPlace" "uint8_t")
  ("clearColor" "MTLClearColor"))

(mtl-desc-struct "MtlRenderPassDepthDesc"
  ("texture" "uint64_t")
  ("level" "uint32_t")
  ("slice" "uint32_t")
  ("loadAction" "MTLLoadAction")
  ("storeAction" "MTLStoreAction")
  ("storageMode" "MTLStorageMode")
  ("clearDepth" "double"))

(mtl-desc-struct "MtlRenderPassStencilDesc"
  ("texture" "uint64_t")
  ("level" "uint32_t")
  ("slice" "uint32_t")
  ("loadAction" "MTLLoadAction")
  ("storeAction" "MTLStoreAction")
  ("storageMode" "MTLStorageMode")
  ("clearStencil" "uint32_t"))

(mtl-desc-struct "MtlRenderPassDesc"
  ("renderTargetWidth" "NSUInteger")
  ("renderTargetHeight" "NSUInteger")
  ("renderTargetArrayLength" "NSUInteger")
  ("defaultRasterSampleCount" "NSUInteger")
  ("colorAttachmentCount" "uint32_t")
  ("colorAttachments" "MtlRenderPassColorDesc" :ptr 1 :len "colorAttachmentCount")
  ("depthAttachment" "MtlRenderPassDepthDesc" :ptr 1)
  ("stencilAttachment" "MtlRenderPassStencilDesc" :ptr 1))

(mtl-desc-struct "MtlVertexLayoutDesc"
  ("binding" "uint32_t")
  ("stride" "NSUInteger")
  ("stepFunction" "MTLVertexStepFunction")
  ("stepRate" "NSUInteger"))

(mtl-desc-struct "MtlVertexAttrDesc"
  ("location" "uint32_t")
  ("bufferIndex" "NSUInteger")
  ("format" "uint32_t")
  ("offset" "NSUInteger"))

(mtl-desc-struct "MtlColorAttachmentPipelineDesc"
  ("pixelFormat" "MTLPixelFormat")
  ("blendingEnabled" "uint8_t")
  ("sourceRGBBlendFactor" "MTLBlendFactor")
  ("destinationRGBBlendFactor" "MTLBlendFactor")
  ("rgbBlendOperation" "MTLBlendOperation")
  ("sourceAlphaBlendFactor" "MTLBlendFactor")
  ("destinationAlphaBlendFactor" "MTLBlendFactor")
  ("alphaBlendOperation" "MTLBlendOperation")
  ("writeMask" "MTLColorWriteMask")
  ("writeEnabled" "uint8_t")
  ("programmableBlending" "uint8_t"))

(mtl-desc-struct "MtlRenderPipelineDesc"
  ("vertexFunction" "uint64_t")
  ("fragmentFunction" "uint64_t")
  ("vertexLayoutCount" "uint32_t")
  ("vertexLayouts" "MtlVertexLayoutDesc" :ptr 1 :len "vertexLayoutCount")
  ("vertexAttrCount" "uint32_t")
  ("vertexAttrs" "MtlVertexAttrDesc" :ptr 1 :len "vertexAttrCount")
  ("inputPrimitiveTopology" "MTLPrimitiveTopologyClass")
  ("rasterSampleCount" "NSUInteger")
  ("alphaToCoverageEnabled" "uint8_t")
  ("alphaToOneEnabled" "uint8_t")
  ("rasterizationEnabled" "uint8_t")
  ("colorAttachmentCount" "uint32_t")
  ("colorAttachments" "MtlColorAttachmentPipelineDesc" :ptr 1 :len "colorAttachmentCount")
  ("depthAttachmentPixelFormat" "MTLPixelFormat")
  ("stencilAttachmentPixelFormat" "MTLPixelFormat"))

(mtl-desc-struct "MtlStencilDesc"
  ("stencilCompareFunction" "MTLCompareFunction")
  ("stencilFailureOperation" "MTLStencilOperation")
  ("depthFailureOperation" "MTLStencilOperation")
  ("depthStencilPassOperation" "MTLStencilOperation")
  ("readMask" "uint32_t")
  ("writeMask" "uint32_t"))

(mtl-desc-struct "MtlDepthStencilDesc"
  ("depthTestEnabled" "uint8_t")
  ("depthWriteEnabled" "uint8_t")
  ("depthCompareFunction" "MTLCompareFunction")
  ("stencilTestEnabled" "uint8_t")
  ("frontFaceStencil" "MtlStencilDesc")
  ("backFaceStencil" "MtlStencilDesc"))

(mtl-desc-struct "MtlSamplerDesc"
  ("minFilter" "MTLSamplerMinMagFilter")
  ("magFilter" "MTLSamplerMinMagFilter")
  ("mipFilter" "MTLSamplerMipFilter")
  ("maxAnisotropy" "NSUInteger")
  ("sAddressMode" "MTLSamplerAddressMode")
  ("tAddressMode" "MTLSamplerAddressMode")
  ("rAddressMode" "MTLSamplerAddressMode")
  ("borderColor" "MTLSamplerBorderColor")
  ("normalizedCoordinates" "uint8_t")
  ("lodMinClamp" "float")
  ("lodMaxClamp" "float")
  ("lodBias" "float")
  ("compareFunction" "MTLCompareFunction")
  ("compareEnabled" "uint8_t")
  ("supportArgumentBuffers" "uint8_t"))

(mtl-desc-struct "MtlTextureViewDesc"
  ("texture" "uint64_t")
  ("pixelFormat" "MTLPixelFormat")
  ("textureType" "MTLTextureType")
  ("baseMipLevel" "uint32_t")
  ("levelCount" "uint32_t")
  ("baseArrayLayer" "uint32_t")
  ("layerCount" "uint32_t")
  ("swizzle" "MTLTextureSwizzleChannels")
  ("storageMode" "MTLStorageMode"))

(mtl-desc-struct "MtlLibraryDesc"
  ("source" "void" :ptr 1)
  ("length" "uint32_t")
  ("mathMode" "MTLMathMode")
  ("mathFloatingPointFunctions" "MTLMathFloatingPointFunctions"))
