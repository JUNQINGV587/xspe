;;;; gxmvkus.lisp - a stand-in for the USSE translation in the presenter's Vita draws: flat-colour programs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; TO BE REPLACED: the USSE -> SPIR-V pair (src/isel/ussespv*.lisp,
;;;; ussespv-program) is in the tree, but its interface (a USSE-SHADE-KEY, a
;;;; USSESPV-MODULE) and gxmvk.lisp's do not agree yet (branch vita-r2-wip
;;;; holds the work begun). Until then the presenter's Vita draws
;;;; (gxmvk.lisp) take their programs from here:
;;;;
;;;;   (gxmstub-gxp addr)                 1 when a GXP is at ADDR, else 0
;;;;   (gxmstub-program addr stage key)   the SPIR-V module of the GXP at ADDR for STAGE
;;;;                                      (0 vertex, 1 fragment) and KEY: its word count, 0
;;;;                                      on failure; the words in *GXMSTUB-WORDS*, its
;;;;                                      interface in *GXMSTUB-IFACE* (a SHADE-IFACE: the
;;;;                                      inputs it reads, the texture units it samples)
;;;;
;;;; The contract the translation keeps (gxmvk.lisp's header): an attribute at
;;;; its location (its rank among the GXP's attributes), the uniform buffers
;;;; in the data block of set 1 binding 2, texture unit u at set 0 binding u,
;;;; the vertex program's z turned from [-w, w] into [0, w].
;;;;
;;;; The stub's programs read no USSE code:
;;;;
;;;;   vertex    the attribute whose semantic is POSITION (else the first) to
;;;;             Position as clip coordinates; the first other attribute to output
;;;;             location 0 (zero without one)
;;;;   fragment  when the GXP has a sampler parameter, its texture unit (its
;;;;             resource index) sampled at input location 0's x and y; else one
;;;;             colour, made from a hash of the GXP's bytes (each channel 0.25 to
;;;;             1.0, opaque)

(in-package :isel)

(defmacro define-gxmstub-words ()
  `(progn
     (declaim (type (simple-array (unsigned-byte 32) (,(isa.spirv::spv-total-words))) *gxmstub-words*)
              (type shade-iface *gxmstub-iface*))
     (defvar *gxmstub-words* (isa.spirv::make-spv-words))
     (defvar *gxmstub-iface* (make-shade-iface))))
(define-gxmstub-words)

(defun gxmstub-gxp (addr)
  "1 when a GXP program is at ADDR"
  (declare (type u32 addr))
  (isa.gxm:gxp-p addr))

(defun gxmstub-attributes (gxp)
  "the stub's two attribute ranks: the position's (low 8 bits) and the other's (next 8, #xFF for none)"
  (declare (type u32 gxp))
  (let ((rank 0) (pos #xFF) (other #xFF))
    (declare (type u32 rank pos other))
    (dotimes (i (min 1024 (isa.gxm:gxp-param-count gxp)))
      (let ((q (isa.gxm:gxp-param gxp i)))
        (when (= (isa.gxm:gxp-param-category q) 0)
          (if (and (= pos #xFF) (= (isa.gxm:gxp-param-semantic q) 11))
              (setq pos rank)
              (when (= other #xFF) (setq other rank)))
          (setq rank (+ rank 1)))))
    ;; no POSITION: the first attribute is the position, the second the other
    (when (= pos #xFF)
      (setq pos 0 other (if (> rank 1) 1 #xFF)))
    (logior pos (ash other 8))))

(defun gxmstub-sampler (gxp)
  "the texture unit of the GXP's first sampler parameter, #xFF for none"
  (declare (type u32 gxp))
  (let ((u #xFF))
    (declare (type u32 u))
    (dotimes (i (min 1024 (isa.gxm:gxp-param-count gxp)))
      (let ((q (isa.gxm:gxp-param gxp i)))
        (when (and (= u #xFF) (= (isa.gxm:gxp-param-category q) 2) (< (isa.gxm:gxp-param-resource q) 16))
          (setq u (isa.gxm:gxp-param-resource q)))))
    u))

(defun gxmstub-vertex (m pos other)
  (declare (type isa.spirv::spv-module m) (type u32 pos other))
  (isa.spirv:spv-op m OpCapability 'Shader)
  (isa.spirv:spv-op m OpMemoryModel 'Logical 'GLSL450)
  (let* ((main (isa.spirv::spv-id m))
         (void (isa.spirv:spv-op m OpTypeVoid :new))
         (fn (isa.spirv:spv-op m OpTypeFunction :new void))
         (f32 (isa.spirv:spv-op m OpTypeFloat :new 32))
         (v4 (isa.spirv:spv-op m OpTypeVector :new f32 4))
         (in (isa.spirv:spv-op m OpTypePointer :new 'Input v4))
         (out (isa.spirv:spv-op m OpTypePointer :new 'Output v4))
         (half (isa.spirv:spv-op m OpConstant f32 :new (f32-bits 0.5)))
         (zero (isa.spirv:spv-op m OpConstant f32 :new 0))
         (vpos (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (voth (if (= other #xFF) 0 (isa.spirv:spv-op-in m :types OpVariable in :new 'Input)))
         (glpos (isa.spirv:spv-op-in m :types OpVariable out :new 'Output))
         (vout (isa.spirv:spv-op-in m :types OpVariable out :new 'Output)))
    (if (= other #xFF)
        (isa.spirv:spv-op m OpEntryPoint 'Vertex main "main" vpos glpos vout)
        (isa.spirv:spv-op m OpEntryPoint 'Vertex main "main" vpos voth glpos vout))
    (isa.spirv:spv-op m OpDecorate vpos 'Location pos)
    (unless (= other #xFF) (isa.spirv:spv-op m OpDecorate voth 'Location other))
    (isa.spirv:spv-op m OpDecorate glpos 'BuiltIn 'Position)
    (isa.spirv:spv-op m OpDecorate vout 'Location 0)
    (isa.spirv:spv-op m OpFunction void main 'None fn)
    (isa.spirv:spv-op m OpLabel :new)
    (let* ((p (isa.spirv:spv-op m OpLoad v4 :new vpos))
           (z (isa.spirv:spv-op m OpCompositeExtract f32 :new p 2))
           (w (isa.spirv:spv-op m OpCompositeExtract f32 :new p 3))
           (z2 (isa.spirv:spv-op m OpFMul f32 :new (isa.spirv:spv-op m OpFAdd f32 :new z w) half))
           (q (isa.spirv:spv-op m OpCompositeInsert v4 :new z2 p 2)))
      (isa.spirv:spv-op m OpStore glpos q)
      (if (= other #xFF)
          (isa.spirv:spv-op m OpStore vout (isa.spirv:spv-op m OpCompositeConstruct v4 :new zero zero zero zero))
          (isa.spirv:spv-op m OpStore vout (isa.spirv:spv-op m OpLoad v4 :new voth))))
    (isa.spirv:spv-op m OpReturn)
    (isa.spirv:spv-op m OpFunctionEnd))
  nil)

(defun gxmstub-fragment (m unit color)
  "UNIT #xFF: the colour COLOR (bytes R G B from the low); else texture UNIT at input 0's x y"
  (declare (type isa.spirv::spv-module m) (type u32 unit) (type u64 color))
  (isa.spirv:spv-op m OpCapability 'Shader)
  (isa.spirv:spv-op m OpMemoryModel 'Logical 'GLSL450)
  (let* ((main (isa.spirv::spv-id m))
         (void (isa.spirv:spv-op m OpTypeVoid :new))
         (fn (isa.spirv:spv-op m OpTypeFunction :new void))
         (f32 (isa.spirv:spv-op m OpTypeFloat :new 32))
         (v2 (isa.spirv:spv-op m OpTypeVector :new f32 2))
         (v4 (isa.spirv:spv-op m OpTypeVector :new f32 4))
         (in (isa.spirv:spv-op m OpTypePointer :new 'Input v4))
         (out (isa.spirv:spv-op m OpTypePointer :new 'Output v4))
         (img (if (= unit #xFF) 0 (isa.spirv:spv-op m OpTypeImage :new f32 (isa.spirv::spv-enum Dim "2D") 0 0 0 1 'Unknown)))
         (simg (if (= unit #xFF) 0 (isa.spirv:spv-op m OpTypeSampledImage :new img)))
         (psimg (if (= unit #xFF) 0 (isa.spirv:spv-op m OpTypePointer :new 'UniformConstant simg)))
         (tex (if (= unit #xFF) 0 (isa.spirv:spv-op-in m :types OpVariable psimg :new 'UniformConstant)))
         (vin (isa.spirv:spv-op-in m :types OpVariable in :new 'Input))
         (o (isa.spirv:spv-op-in m :types OpVariable out :new 'Output)))
    (isa.spirv:spv-op m OpEntryPoint 'Fragment main "main" vin o)
    (isa.spirv:spv-op m OpExecutionMode main 'OriginUpperLeft)
    (isa.spirv:spv-op m OpDecorate vin 'Location 0)
    (isa.spirv:spv-op m OpDecorate o 'Location 0)
    (unless (= unit #xFF)
      (isa.spirv:spv-op m OpDecorate tex 'DescriptorSet 0)
      (isa.spirv:spv-op m OpDecorate tex 'Binding unit))
    (let ((r (isa.spirv:spv-op m OpConstant f32 :new (f32-bits (+ 0.25 (* 0.75 (/ (float (ldb (byte 8 0) color) 1.0) 255.0))))))
          (gr (isa.spirv:spv-op m OpConstant f32 :new (f32-bits (+ 0.25 (* 0.75 (/ (float (ldb (byte 8 8) color) 1.0) 255.0))))))
          (b (isa.spirv:spv-op m OpConstant f32 :new (f32-bits (+ 0.25 (* 0.75 (/ (float (ldb (byte 8 16) color) 1.0) 255.0))))))
          (one (isa.spirv:spv-op m OpConstant f32 :new (f32-bits 1.0))))
      (isa.spirv:spv-op m OpFunction void main 'None fn)
      (isa.spirv:spv-op m OpLabel :new)
      (if (= unit #xFF)
          (isa.spirv:spv-op m OpStore o (isa.spirv:spv-op m OpCompositeConstruct v4 :new r gr b one))
          (let* ((v (isa.spirv:spv-op m OpLoad v4 :new vin))
                 (uv (isa.spirv:spv-op m OpVectorShuffle v2 :new v v 0 1))
                 (s (isa.spirv:spv-op m OpLoad simg :new tex)))
            (isa.spirv:spv-op m OpStore o (isa.spirv:spv-op m OpImageSampleImplicitLod v4 :new s uv)))))
    (isa.spirv:spv-op m OpReturn)
    (isa.spirv:spv-op m OpFunctionEnd))
  nil)

(defun gxmstub-program (gxp stage key)
  "the stub's module of the GXP at GXP for STAGE -> its word count (words in *GXMSTUB-WORDS*), 0 when there
   is no GXP; *GXMSTUB-IFACE* its interface"
  (declare (type u32 gxp stage) (type u64 key) (ignorable key))
  (let ((m present::*present-spv*) (f *gxmstub-iface*))
    (shade-iface-reset f stage)
    (when (= (gxmstub-gxp gxp) 0) (return-from gxmstub-program 0))
    (present::present-spv-clear m)
    (if (= stage 0)
        (let* ((a (gxmstub-attributes gxp)) (pos (ldb (byte 8 0) a)) (other (ldb (byte 8 8) a)))
          (declare (type u32 a pos other))
          (setf (sif-in-used f) (logior (ash 1 pos) (if (= other #xFF) 0 (ash 1 other))))
          (gxmstub-vertex m pos other))
        (let ((u (gxmstub-sampler gxp)))
          (declare (type u32 u))
          (unless (= u #xFF) (setf (sif-sampler-used f) (ash 1 u)))
          (gxmstub-fragment m u (host-mem-hash gxp (min 65536 (max 16 (isa.gxm:gxp-size gxp)))))))
    (isa.spirv:spv-finish m *gxmstub-words* #x00010000)))
