;; A graphics state with values across most groups for the Metal emitter tests.

(in-package :isa.mtl)

(defun set-up-state (gfx)
  "populate GFX with representative state across groups"
  (declare (type gfx gfx))
  (setf (gs program (gfx-code shade-stage vertex) identity) #x51 (gs program (gfx-code shade-stage fragment) identity) #x52
        (gs primitive topology) (gfx-code topology triangle-strip)
        (gs primitive restart) 1)
  (setf (gs vertex-binding count) 2
        (gs vertex-binding 0 stride) 16
        (gs vertex-binding 1 stride) 8
        (gs vertex-binding 1 input-rate) (gfx-code input-rate instance))
  (setf (gs vertex-attribute 0 enable) 1 (gs vertex-attribute 0 format) (mtl-value MTLVertexFormatFloat4)
        (gs vertex-attribute 5 enable) 1 (gs vertex-attribute 5 binding) 1
        (gs vertex-attribute 5 format) (mtl-value MTLVertexFormatFloat2) (gs vertex-attribute 5 offset) 4)
  (setf (gs viewport count) 1 (gs viewport 0 width) 1280.0 (gs viewport 0 height) 720.0
        (gs scissor count) 1 (gs scissor 0 width) 1280 (gs scissor 0 height) 720)
  (setf (gs raster cull-mode) (gfx-code cull-mode back)
        (gs raster front-face) (gfx-code front-face clockwise)
        (gs raster line-width) 1.5
        (gs depth-bias enable) 1 (gs depth-bias slope) -0.25)
  (setf (gs depth test) 1 (gs depth write) 1 (gs depth compare) (gfx-code compare-op less-or-equal)
        (gs stencil test) 1 (gs stencil-face 1 pass-op) (gfx-code stencil-op increment-and-wrap)
        (gs stencil-face 1 reference) 9)
  (setf (gs blend count) 2
        (gs blend 0 enable) 1
        (gs blend 0 src-color) (gfx-code blend-factor src-alpha)
        (gs blend 0 dst-color) (gfx-code blend-factor one-minus-src-alpha)
        (gs blend 1 write-mask) 7 (gs blend 1 write-enable) 0
        (gs blend-constant b) 0.5)
  (setf (gs color-target count) 2
        (gs color-target 0 format) (mtl-value MTLPixelFormatBGRA8Unorm)
        (gs color-target 1 format) (mtl-value MTLPixelFormatRGBA16Float)
        (gs depth-target format) (mtl-value MTLPixelFormatDepth32Float_Stencil8)
        (gs depth-target stencil-format) (mtl-value MTLPixelFormatDepth32Float_Stencil8))
  (setf (gs attachment 0 view) #xA0 (gs attachment 1 view) #xA1
        (gs depth-attachment view) #xD0 (gs depth-attachment stencil-view) #xD0
        (gs pass width) 1280 (gs pass height) 720 (gs pass layers) 1
        (gs clear r) 0.25 (gs clear a) 1.0 (gs clear depth) 1.0)
  nil)
