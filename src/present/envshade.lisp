;;;; envshade.lisp - the texture-environment stages of the abstract state as SPIR-V: a fragment shader per state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A GPU whose fragments are coloured by fixed-function combiner stages
;;;; says them in the abstract state (src/core/gfx.lisp: ENV-STAGE and
;;;; ENV-BUFFER, FOG of source DEPTH-LUT with FOG-LUT and FOG-DEPTH,
;;;; ALPHA-TEST, textures 0-2). The presenter draws such a state with a
;;;; fragment shader written from those fields when a pipeline is made: each
;;;; stage's sources, operands and operations as SPIR-V instructions, as
;;;; gfx.lisp says them. Whatever varies per draw and not per pipeline (the
;;;; stages' constants, the buffer's first colour, the fog colour and table,
;;;; the alpha reference) is read from the draw's data block. The vertices are
;;;; already transformed (clip coordinates): the vertex shader passes them on.
;;;;
;;;;   vertex inputs   location 0 the clip position, 1 the colour, 2 texture
;;;;                   coordinates 0 and 1 (s0 t0 s1 t1), 3 texture
;;;;                   coordinate 2 (s2 t2), each a vec4
;;;;   textures        set 0, binding u: unit u's combined image sampler
;;;;                   (u 0-2), sampled at (s, 1 - t): row 0 of the image is
;;;;                   the texture's top
;;;;   data block      set 1, binding 2 (a storage buffer at a dynamic offset,
;;;;                   host-vkp-bind-gcn), 32-bit words: 0-5 the stages'
;;;;                   constants (#xAABBGGRR), 6 the buffer's first colour, 7
;;;;                   the fog colour, 8 the alpha reference (0-255), 16-143
;;;;                   the fog table (the value in bits 0-15, the signed delta
;;;;                   in bits 16-31)
;;;;
;;;; The channels are computed as floats in [0, 1]; the stages' 8-bit
;;;; integer arithmetic (a / 255 truncated) is not followed bit for bit.

(in-package :present)

(declaim (type u32 *es-f32* *es-v2* *es-v3* *es-v4* *es-u32* *es-i32* *es-bool* *es-glsl* *es-data* *es-p-u32*
               *es-zero* *es-one* *es-half* *es-zero3* *es-one3* *es-half3*))
(defparameter *es-f32* 0)
(defparameter *es-v2* 0)
(defparameter *es-v3* 0)
(defparameter *es-v4* 0)
(defparameter *es-u32* 0)
(defparameter *es-i32* 0)
(defparameter *es-bool* 0)
(defparameter *es-glsl* 0)
(defparameter *es-data* 0)
(defparameter *es-p-u32* 0)
(defparameter *es-zero* 0)
(defparameter *es-one* 0)
(defparameter *es-half* 0)
(defparameter *es-zero3* 0)
(defparameter *es-one3* 0)
(defparameter *es-half3* 0)

(defmacro es-m () '*present-spv*)

(defun es-fconst (x)
  "an f32 constant of the bits X"
  (declare (type u32 x))
  (isa.spirv:spv-op (es-m) OpConstant *es-f32* :new x))

(defun es-splat3 (c)
  (declare (type u32 c))
  (isa.spirv:spv-op (es-m) OpConstantComposite *es-v3* :new c c c))

(defun es-splat-run (x)
  "a vec3 of the f32 id X in each component"
  (declare (type u32 x))
  (isa.spirv:spv-op (es-m) OpCompositeConstruct *es-v3* :new x x x))

(defun es-ty (vec)
  "the type of a channel value: vec3 (VEC 1) or f32"
  (declare (type u1 vec))
  (if (= vec 1) *es-v3* *es-f32*))

(defun es-add (vec a b) (declare (type u1 vec) (type u32 a b)) (isa.spirv:spv-op (es-m) OpFAdd (es-ty vec) :new a b))
(defun es-sub (vec a b) (declare (type u1 vec) (type u32 a b)) (isa.spirv:spv-op (es-m) OpFSub (es-ty vec) :new a b))
(defun es-mul (vec a b) (declare (type u1 vec) (type u32 a b)) (isa.spirv:spv-op (es-m) OpFMul (es-ty vec) :new a b))
(defun es-min (vec a b)
  (declare (type u1 vec) (type u32 a b))
  (isa.spirv:spv-op (es-m) OpExtInst (es-ty vec) :new *es-glsl* (isa.spirv::glsl-inst FMin) a b))
(defun es-max (vec a b)
  (declare (type u1 vec) (type u32 a b))
  (isa.spirv:spv-op (es-m) OpExtInst (es-ty vec) :new *es-glsl* (isa.spirv::glsl-inst FMax) a b))
(defun es-sat (vec a)
  "A clamped to [0, 1]"
  (declare (type u1 vec) (type u32 a))
  (es-min vec (es-max vec a (if (= vec 1) *es-zero3* *es-zero*)) (if (= vec 1) *es-one3* *es-one*)))

(defun es-sat4 (v)
  "the vec4 V clamped to [0, 1]"
  (declare (type u32 v))
  (let ((m (es-m)))
    (isa.spirv:spv-op m OpExtInst *es-v4* :new *es-glsl* (isa.spirv::glsl-inst FClamp) v
                      (isa.spirv:spv-op m OpConstantComposite *es-v4* :new *es-zero* *es-zero* *es-zero* *es-zero*)
                      (isa.spirv:spv-op m OpConstantComposite *es-v4* :new *es-one* *es-one* *es-one* *es-one*))))

(defun es-word (index)
  "word INDEX (an u32 id) of the data block -> an u32 id"
  (declare (type u32 index))
  (let ((m (es-m)))
    (isa.spirv:spv-op m OpLoad *es-u32* :new
                      (isa.spirv:spv-op m OpAccessChain *es-p-u32* :new *es-data*
                                        (isa.spirv:spv-op m OpConstant *es-i32* :new 0) index))))

(defun es-word-at (k)
  (declare (type u32 k))
  (es-word (isa.spirv:spv-op (es-m) OpConstant *es-u32* :new k)))

(defun es-rgba (w)
  "the colour #xAABBGGRR of u32 id W as a vec4 in [0, 1]"
  (declare (type u32 w))
  (isa.spirv:spv-op (es-m) OpExtInst *es-v4* :new *es-glsl* (isa.spirv::glsl-inst UnpackUnorm4x8) w))

(defun es-rgb (v)
  (declare (type u32 v))
  (isa.spirv:spv-op (es-m) OpVectorShuffle *es-v3* :new v v 0 1 2))

(defun es-chan (v k)
  (declare (type u32 v) (type (unsigned-byte 2) k))
  (isa.spirv:spv-op (es-m) OpCompositeExtract *es-f32* :new v k))

(defun es-color-operand (v operand)
  "the vec3 an env-operand OPERAND takes of the vec4 V"
  (declare (type u32 v operand))
  (let ((m (es-m)))
    (case operand
      (0 (es-rgb v))
      (1 (es-sub 1 *es-one3* (es-rgb v)))
      (2 (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 3 3 3))
      (3 (es-sub 1 *es-one3* (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 3 3 3)))
      (4 (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 0 0 0))
      (5 (es-sub 1 *es-one3* (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 0 0 0)))
      (6 (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 1 1 1))
      (7 (es-sub 1 *es-one3* (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 1 1 1)))
      (8 (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 2 2 2))
      (9 (es-sub 1 *es-one3* (isa.spirv:spv-op m OpVectorShuffle *es-v3* :new v v 2 2 2)))
      (otherwise *es-zero3*))))

(defun es-alpha-operand (v operand)
  "the f32 an env-operand OPERAND takes of the vec4 V"
  (declare (type u32 v operand))
  (case operand
    ((0 2) (es-chan v 3))
    ((1 3) (es-sub 0 *es-one* (es-chan v 3)))
    (4 (es-chan v 0))
    (5 (es-sub 0 *es-one* (es-chan v 0)))
    (6 (es-chan v 1))
    (7 (es-sub 0 *es-one* (es-chan v 1)))
    (8 (es-chan v 2))
    (9 (es-sub 0 *es-one* (es-chan v 2)))
    (otherwise *es-zero*)))

(defun es-combine (vec op a b c)
  "env-op OP of the operands A B C (vec3 when VEC is 1, else f32), clamped to [0, 1]; dot3 is the caller's"
  (declare (type u1 vec) (type u32 op a b c))
  (let ((one (if (= vec 1) *es-one3* *es-one*)) (half (if (= vec 1) *es-half3* *es-half*)))
    (case op
      (0 a)
      (1 (es-mul vec a b))
      (2 (es-sat vec (es-add vec a b)))
      (3 (es-sat vec (es-sub vec (es-add vec a b) half)))
      (4 (es-add vec (es-mul vec a c) (es-mul vec b (es-sub vec one c))))
      (5 (es-sat vec (es-sub vec a b)))
      (8 (es-sat vec (es-add vec (es-mul vec a b) c)))
      (9 (es-mul vec (es-sat vec (es-add vec a b)) c))
      (otherwise (if (= vec 1) *es-zero3* *es-zero*)))))

(defun es-dot3 (a b)
  "4 ((A - 0.5) . (B - 0.5)), clamped to [0, 1] (f32)"
  (declare (type u32 a b))
  (es-sat 0 (es-mul 0 (es-fconst #x40800000)
                    (isa.spirv:spv-op (es-m) OpDot *es-f32* :new (es-sub 1 a *es-half3*) (es-sub 1 b *es-half3*)))))

(defun es-scale (vec x s)
  "X times the stage's scale S (1, 2 or 4), clamped to [0, 1]"
  (declare (type u1 vec) (type u32 x s))
  (if (<= s 1)
      x
      (let ((k (es-fconst (if (= s 2) #x40000000 #x40800000))))
        (es-sat vec (es-mul vec x (if (= vec 1) (es-splat3 k) k))))))

(declaim (type (simple-array u32 (4)) *es-textures*))
(defparameter *es-textures* (make-array 4 :element-type 'u32 :initial-element 0)) ; the units' sampled vec4 ids

(defun es-source (k buffer constant previous color)
  "the vec4 id of env-source K: the iterated COLOR, a texture (*ES-TEXTURES*), the BUFFER, the stage's
   CONSTANT, the PREVIOUS stage's result; the lighting colours zero (lighting is not drawn here)"
  (declare (type u32 k buffer constant previous color))
  (case k
    (0 color)
    ((3 4 5 6) (aref *es-textures* (- k 3)))
    (7 buffer)
    (8 constant)
    (9 previous)
    (otherwise (isa.spirv:spv-op (es-m) OpConstantComposite *es-v4* :new *es-zero* *es-zero* *es-zero* *es-zero*))))

(defun es-compare (op a b)
  "a bool id: A op B (gfx compare-op OP) on f32 ids"
  (declare (type u32 op a b))
  (let ((m (es-m)))
    (case op
      (0 (isa.spirv:spv-op m OpConstantFalse *es-bool* :new))
      (1 (isa.spirv:spv-op m OpFOrdLessThan *es-bool* :new a b))
      (2 (isa.spirv:spv-op m OpFOrdEqual *es-bool* :new a b))
      (3 (isa.spirv:spv-op m OpFOrdLessThanEqual *es-bool* :new a b))
      (4 (isa.spirv:spv-op m OpFOrdGreaterThan *es-bool* :new a b))
      (5 (isa.spirv:spv-op m OpFOrdNotEqual *es-bool* :new a b))
      (6 (isa.spirv:spv-op m OpFOrdGreaterThanEqual *es-bool* :new a b))
      (otherwise (isa.spirv:spv-op m OpConstantTrue *es-bool* :new)))))

(defun present-env-key (g)
  "the hash of what the fragment shader of state G is written from"
  (declare (type gfx g))
  (let ((h #xCBF29CE484222325))
    (declare (type u64 h))
    (setq h (present-mix h (gfx-ref g env-stage count)))
    (dotimes (s 6)
      (setq h (present-mix h (logior (gfx-ref g env-stage s color-source0) (ash (gfx-ref g env-stage s color-source1) 4)
                                     (ash (gfx-ref g env-stage s color-source2) 8) (ash (gfx-ref g env-stage s alpha-source0) 12)
                                     (ash (gfx-ref g env-stage s alpha-source1) 16) (ash (gfx-ref g env-stage s alpha-source2) 20)
                                     (ash (gfx-ref g env-stage s color-op) 24) (ash (gfx-ref g env-stage s alpha-op) 28)
                                     (ash (gfx-ref g env-stage s buffer-color) 32) (ash (gfx-ref g env-stage s buffer-alpha) 33))))
      (setq h (present-mix h (logior (gfx-ref g env-stage s color-operand0) (ash (gfx-ref g env-stage s color-operand1) 4)
                                     (ash (gfx-ref g env-stage s color-operand2) 8) (ash (gfx-ref g env-stage s alpha-operand0) 12)
                                     (ash (gfx-ref g env-stage s alpha-operand1) 16) (ash (gfx-ref g env-stage s alpha-operand2) 20)
                                     (ash (gfx-ref g env-stage s color-scale) 24) (ash (gfx-ref g env-stage s alpha-scale) 32)))))
    (dotimes (u 3)
      (setq h (present-mix h (logior (gfx-ref g texture u enable) (ash (gfx-ref g texture u control) 1)))))
    (present-mix h (logior (gfx-ref g fog enable) (ash (gfx-ref g fog source) 1) (ash (gfx-ref g fog-depth flip) 8)
                           (ash (gfx-ref g alpha-test enable) 9) (ash (gfx-ref g alpha-test compare) 10)))))

(defun es-header (m)
  "capability, memory model, the GLSL import and the common types"
  (declare (type isa.spirv::spv-module m))
  (present-spv-clear m)
  (isa.spirv:spv-op m OpCapability 'Shader)
  (setq *es-glsl* (isa.spirv:spv-op m OpExtInstImport :new "GLSL.std.450"))
  (isa.spirv:spv-op m OpMemoryModel 'Logical 'GLSL450)
  (setq *es-f32* (isa.spirv:spv-op m OpTypeFloat :new 32)
        *es-u32* (isa.spirv:spv-op m OpTypeInt :new 32 0)
        *es-i32* (isa.spirv:spv-op m OpTypeInt :new 32 1)
        *es-bool* (isa.spirv:spv-op m OpTypeBool :new))
  (setq *es-v2* (isa.spirv:spv-op m OpTypeVector :new *es-f32* 2)
        *es-v3* (isa.spirv:spv-op m OpTypeVector :new *es-f32* 3)
        *es-v4* (isa.spirv:spv-op m OpTypeVector :new *es-f32* 4))
  nil)

(defun present-env-vertex-shader (m)
  "the vertex shader: location 0 to Position, locations 1-3 to outputs 0-2"
  (declare (type isa.spirv::spv-module m))
  (es-header m)
  (let* ((main (isa.spirv::spv-id m))
         (void (isa.spirv:spv-op m OpTypeVoid :new))
         (fn (isa.spirv:spv-op m OpTypeFunction :new void))
         (in (isa.spirv:spv-op m OpTypePointer :new 'Input *es-v4*))
         (out (isa.spirv:spv-op m OpTypePointer :new 'Output *es-v4*))
         (i0 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (i1 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (i2 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (i3 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (pos (isa.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (o0 (isa.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (o1 (isa.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (o2 (isa.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (one (es-fconst #x3F800000)) (minus (es-fconst #xBF800000))
         (flip (isa.spirv:spv-op m OpConstantComposite *es-v4* :new one minus minus one)))
    (isa.spirv:spv-op m OpEntryPoint 'Vertex main "main" i0 i1 i2 i3 pos o0 o1 o2)
    (isa.spirv:spv-op m OpDecorate i0 'Location 0)
    (isa.spirv:spv-op m OpDecorate i1 'Location 1)
    (isa.spirv:spv-op m OpDecorate i2 'Location 2)
    (isa.spirv:spv-op m OpDecorate i3 'Location 3)
    (isa.spirv:spv-op m OpDecorate pos 'BuiltIn 'Position)
    (isa.spirv:spv-op m OpDecorate o0 'Location 0)
    (isa.spirv:spv-op m OpDecorate o1 'Location 1)
    (isa.spirv:spv-op m OpDecorate o2 'Location 2)
    (isa.spirv:spv-op m OpFunction void main 'None fn)
    (isa.spirv:spv-op m OpLabel :new)
    ;; y and z negated: the PICA's clip z runs from 0 to -w, its colour buffer's memory from the top row
    (isa.spirv:spv-op m OpStore pos (isa.spirv:spv-op m OpFMul *es-v4* :new (isa.spirv:spv-op m OpLoad *es-v4* :new i0) flip))
    (isa.spirv:spv-op m OpStore o0 (isa.spirv:spv-op m OpLoad *es-v4* :new i1))
    (isa.spirv:spv-op m OpStore o1 (isa.spirv:spv-op m OpLoad *es-v4* :new i2))
    (isa.spirv:spv-op m OpStore o2 (isa.spirv:spv-op m OpLoad *es-v4* :new i3))
    (isa.spirv:spv-op m OpReturn)
    (isa.spirv:spv-op m OpFunctionEnd))
  nil)

(defun present-env-fragment-shader (m g)
  "the fragment shader of state G's texture-environment stages, fog and alpha test (see the header)"
  (declare (type isa.spirv::spv-module m) (type gfx g))
  (es-header m)
  (let* ((main (isa.spirv::spv-id m))
         (void (isa.spirv:spv-op m OpTypeVoid :new))
         (fn (isa.spirv:spv-op m OpTypeFunction :new void))
         (in (isa.spirv:spv-op m OpTypePointer :new 'Input *es-v4*))
         (out (isa.spirv:spv-op m OpTypePointer :new 'Output *es-v4*))
         (image (isa.spirv:spv-op m OpTypeImage :new *es-f32* (isa.spirv::spv-enum Dim "2D") 0 0 0 1 'Unknown))
         (sampled (isa.spirv:spv-op m OpTypeSampledImage :new image))
         (psampled (isa.spirv:spv-op m OpTypePointer :new 'UniformConstant sampled))
         (rt (isa.spirv:spv-op m OpTypeRuntimeArray :new *es-u32*))
         (st (isa.spirv:spv-op m OpTypeStruct :new rt))
         (pst (isa.spirv:spv-op m OpTypePointer :new 'Uniform st))
         (col (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (tc01 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (tc2 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (frag (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (o0 (isa.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (s0 (isa.spirv:spv-op-in m :types OpVariable psampled :new 'UniformConstant))
         (s1 (isa.spirv:spv-op-in m :types OpVariable psampled :new 'UniformConstant))
         (s2 (isa.spirv:spv-op-in m :types OpVariable psampled :new 'UniformConstant))
         (textures *es-textures*)
         (n (min 6 (gfx-ref g env-stage count))))
    (declare (type u32 n))
    (setq *es-p-u32* (isa.spirv:spv-op m OpTypePointer :new 'Uniform *es-u32*)
          *es-data* (isa.spirv:spv-op-in m :types OpVariable pst :new 'Uniform))
    (setq *es-zero* (es-fconst 0) *es-one* (es-fconst #x3F800000) *es-half* (es-fconst #x3F000000))
    (setq *es-zero3* (es-splat3 *es-zero*) *es-one3* (es-splat3 *es-one*) *es-half3* (es-splat3 *es-half*))
    (isa.spirv:spv-op m OpEntryPoint 'Fragment main "main" col tc01 tc2 frag o0)
    (isa.spirv:spv-op m OpExecutionMode main 'OriginUpperLeft)
    (isa.spirv:spv-op m OpDecorate col 'Location 0)
    (isa.spirv:spv-op m OpDecorate tc01 'Location 1)
    (isa.spirv:spv-op m OpDecorate tc2 'Location 2)
    (isa.spirv:spv-op m OpDecorate frag 'BuiltIn 'FragCoord)
    (isa.spirv:spv-op m OpDecorate o0 'Location 0)
    (isa.spirv:spv-op m OpDecorate s0 'DescriptorSet 0)
    (isa.spirv:spv-op m OpDecorate s0 'Binding 0)
    (isa.spirv:spv-op m OpDecorate s1 'DescriptorSet 0)
    (isa.spirv:spv-op m OpDecorate s1 'Binding 1)
    (isa.spirv:spv-op m OpDecorate s2 'DescriptorSet 0)
    (isa.spirv:spv-op m OpDecorate s2 'Binding 2)
    (isa.spirv:spv-op m OpDecorate rt 'ArrayStride 4)
    (isa.spirv:spv-op m OpMemberDecorate st 0 'Offset 0)
    (isa.spirv:spv-op m OpMemberDecorate st 0 'NonWritable)
    (isa.spirv:spv-op m OpDecorate st 'BufferBlock)
    (isa.spirv:spv-op m OpDecorate *es-data* 'DescriptorSet 1)
    (isa.spirv:spv-op m OpDecorate *es-data* 'Binding 2)
    (isa.spirv:spv-op m OpFunction void main 'None fn)
    (isa.spirv:spv-op m OpLabel :new)
    (let* ((color (es-sat4 (isa.spirv:spv-op m OpLoad *es-v4* :new col)))
           (t01 (isa.spirv:spv-op m OpLoad *es-v4* :new tc01))
           (t2 (isa.spirv:spv-op m OpLoad *es-v4* :new tc2))
           (zero4 (isa.spirv:spv-op m OpConstantComposite *es-v4* :new *es-zero* *es-zero* *es-zero* *es-zero*))
           (buffer zero4) (next (es-rgba (es-word-at 6))) (previous zero4))
      (declare (type u32 color t01 t2 zero4 buffer next previous))
      ;; the textures, sampled at (s, 1 - t)
      (dotimes (u 4) (setf (aref textures u) zero4))
      (dotimes (u 3)
        (when (= (gfx-ref g texture u enable) 1)
          (let* ((src (if (= u 0) t01 (if (or (= u 1) (= (gfx-ref g texture u control) 1)) t01 t2)))
                 (k (if (= u 1) 2 (if (and (= u 2) (= (gfx-ref g texture u control) 1)) 2 0)))
                 (sv (es-chan src k))
                 (tv (es-sub 0 *es-one* (es-chan src (+ k 1))))
                 (coord (isa.spirv:spv-op m OpCompositeConstruct *es-v2* :new sv tv))
                 (si (isa.spirv:spv-op m OpLoad sampled :new (case u (0 s0) (1 s1) (otherwise s2)))))
            (setf (aref textures u) (isa.spirv:spv-op m OpImageSampleImplicitLod *es-v4* :new si coord)))))
      ;; the stages
      (dotimes (s n)
        (let* ((constant (es-rgba (es-word-at s)))
               (ca (es-color-operand (es-source (gfx-ref g env-stage s color-source0) buffer constant previous color)
                                     (gfx-ref g env-stage s color-operand0)))
               (cb (es-color-operand (es-source (gfx-ref g env-stage s color-source1) buffer constant previous color)
                                     (gfx-ref g env-stage s color-operand1)))
               (cc (es-color-operand (es-source (gfx-ref g env-stage s color-source2) buffer constant previous color)
                                     (gfx-ref g env-stage s color-operand2)))
               (aa (es-alpha-operand (es-source (gfx-ref g env-stage s alpha-source0) buffer constant previous color)
                                     (gfx-ref g env-stage s alpha-operand0)))
               (ab (es-alpha-operand (es-source (gfx-ref g env-stage s alpha-source1) buffer constant previous color)
                                     (gfx-ref g env-stage s alpha-operand1)))
               (ac (es-alpha-operand (es-source (gfx-ref g env-stage s alpha-source2) buffer constant previous color)
                                     (gfx-ref g env-stage s alpha-operand2)))
               (cop (gfx-ref g env-stage s color-op)) (aop (gfx-ref g env-stage s alpha-op))
               (d (if (or (= cop 6) (= cop 7)) (es-dot3 ca cb) 0))
               (rgb (es-scale 1 (if (or (= cop 6) (= cop 7)) (es-splat-run d) (es-combine 1 cop ca cb cc))
                              (gfx-ref g env-stage s color-scale)))
               (a (es-scale 0 (if (= cop 7) d (es-combine 0 aop aa ab ac)) (gfx-ref g env-stage s alpha-scale)))
               (result (isa.spirv:spv-op m OpCompositeConstruct *es-v4* :new rgb a)))
          (declare (type u32 constant ca cb cc aa ab ac cop aop d rgb a result))
          ;; the buffer the next stage reads is NEXT as it was; then this stage may update NEXT
          (setq buffer next)
          (when (= (gfx-ref g env-stage s buffer-color) 1)
            (setq next (isa.spirv:spv-op m OpVectorShuffle *es-v4* :new result next 0 1 2 7)))
          (when (= (gfx-ref g env-stage s buffer-alpha) 1)
            (setq next (isa.spirv:spv-op m OpVectorShuffle *es-v4* :new next result 0 1 2 7)))
          (setq previous result)))
      ;; fog by the depth's table
      (when (and (= (gfx-ref g fog enable) 1) (= (gfx-ref g fog source) (gfx-code fog-source depth-lut)))
        (let* ((z (es-chan (isa.spirv:spv-op m OpLoad *es-v4* :new frag) 2))
               (d (if (= (gfx-ref g fog-depth flip) 1) (es-sub 0 *es-one* z) z))
               (index (es-mul 0 d (es-fconst #x43000000)))
               (i (es-min 0 (es-max 0 (isa.spirv:spv-op m OpExtInst *es-f32* :new *es-glsl* (isa.spirv::glsl-inst Floor) index)
                                    *es-zero*)
                          (es-fconst #x42FE0000)))
               (f (es-sub 0 index i))
               (e (es-word (isa.spirv:spv-op m OpIAdd *es-u32* :new (isa.spirv:spv-op m OpConvertFToU *es-u32* :new i)
                                             (isa.spirv:spv-op m OpConstant *es-u32* :new 16))))
               (value (isa.spirv:spv-op m OpConvertUToF *es-f32* :new
                                        (isa.spirv:spv-op m OpBitwiseAnd *es-u32* :new e (isa.spirv:spv-op m OpConstant *es-u32* :new #xFFFF))))
               (delta (isa.spirv:spv-op m OpConvertSToF *es-f32* :new
                                        (isa.spirv:spv-op m OpShiftRightArithmetic *es-i32* :new
                                                          (isa.spirv:spv-op m OpBitcast *es-i32* :new e)
                                                          (isa.spirv:spv-op m OpConstant *es-i32* :new 16))))
               (scale (es-fconst (f32-bits (/ 1.0 2047.0))))
               (k (es-sat 0 (es-mul 0 (es-add 0 value (es-mul 0 delta f)) scale)))
               (k3 (isa.spirv:spv-op m OpCompositeConstruct *es-v3* :new k k k))
               (fog (es-rgb (es-rgba (es-word-at 7))))
               (rgb (es-add 1 (es-mul 1 k3 (es-rgb previous)) (es-mul 1 (es-sub 1 *es-one3* k3) fog))))
          (setq previous (isa.spirv:spv-op m OpCompositeConstruct *es-v4* :new rgb (es-chan previous 3)))))
      ;; the alpha test: the alpha in 0..255 against the reference
      (when (= (gfx-ref g alpha-test enable) 1)
        (let* ((a8 (isa.spirv:spv-op m OpExtInst *es-f32* :new *es-glsl* (isa.spirv::glsl-inst Floor)
                                     (es-add 0 (es-mul 0 (es-chan previous 3) (es-fconst #x437F0000)) *es-half*)))
               (ref (isa.spirv:spv-op m OpConvertUToF *es-f32* :new (es-word-at 8)))
               (pass (es-compare (gfx-ref g alpha-test compare) a8 ref))
               (kill (isa.spirv::spv-id m)) (merge (isa.spirv::spv-id m)))
          (isa.spirv:spv-op m OpSelectionMerge merge 'None)
          (isa.spirv:spv-op m OpBranchConditional pass merge kill)
          (isa.spirv:spv-op m OpLabel kill)
          (isa.spirv:spv-op m OpKill)
          (isa.spirv:spv-op m OpLabel merge)))
      (isa.spirv:spv-op m OpStore o0 previous))
    (isa.spirv:spv-op m OpReturn)
    (isa.spirv:spv-op m OpFunctionEnd))
  nil)

(defun present-env-module (a device g kind)
  "the vertex shader (KIND 0) or the fragment shader of state G (KIND 1) as a module -> its handle, 0 on failure"
  (declare (type vk-arena a) (type (unsigned-byte 64) device) (type gfx g) (type u8 kind))
  (let ((m *present-spv*) (words *present-spv-words*))
    (if (= kind 0) (present-env-vertex-shader m) (present-env-fragment-shader m g))
    (let ((n (isa.spirv:spv-finish m words #x00010000)))
      (if (= n 0)
          0
          (let ((code (vk-alloc a "uint32_t" n)))
            (if (= (vka-overflow a) 1)
                0
                (progn
                  (dotimes (i n)
                    (vk-set a "uint32_t" (vk-elt "uint32_t" code i) (aref words i)))
                  (vk-emit-shader-module a device code (* 4 n)))))))))
