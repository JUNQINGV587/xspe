;;;; regs.lisp - the PICA200's command processor: its register file, its shader units, its tables, as one state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PICA's internal registers are 0x300 words, written by command
;;;; lists (cmd.lisp); they are the GPU state, which derive.lisp makes the
;;;; abstract graphics state of a draw. The indices are Azahar's
;;;; (regs_internal.h and the regs_*.h it includes) as ScarletNX's pica.h,
;;;; draw.c and raster.c name them [SCARLETNX] [AZAHAR]; 3dbrew calls them
;;;; GPUREG_* [3DBREW] *(unverified)*. Besides the registers the state
;;;; holds what writes upload: the two shader units' programs, operand
;;;; descriptors and uniforms (state.lisp's PICA), the lighting, fog and
;;;; procedural-texture tables, the default attributes, the immediate-mode
;;;; vertex being formed, and the abstract graphics state the draws derive.

(in-package :isa.pica)

;;; ---- register indices ----------------------------------------------------------------------------

(defconstant +r-irq-request+ #x010)     ; 16 words
(defconstant +r-irq-compare+ #x020)     ; 16 words
(defconstant +r-irq-mask+ #x030)
(defconstant +r-irq-autostop+ #x034)
(defconstant +r-cull+ #x040)
(defconstant +r-viewport-x+ #x041)      ; float24: half the width
(defconstant +r-viewport-y+ #x043)      ; float24: half the height
(defconstant +r-depth-range+ #x04d)     ; float24
(defconstant +r-depth-near+ #x04e)      ; float24
(defconstant +r-vs-out-total+ #x04f)    ; the output map's count
(defconstant +r-vs-out-map+ #x050)      ; 7 words: each output's four semantics
(defconstant +r-scissor-mode+ #x065)
(defconstant +r-scissor-1+ #x066)
(defconstant +r-scissor-2+ #x067)
(defconstant +r-viewport-corner+ #x068)
(defconstant +r-depthmap-enable+ #x06d)
(defconstant +r-tex-main+ #x080)        ; the units enabled (bits 0-2), unit 3 (procedural, bit 3), coordinates
(defconstant +r-tex0+ #x081)            ; border, size, parameters, lod, address; then the cube faces at #x086
(defconstant +r-tex-cube+ #x086)        ; 5 words: the -x +y -y +z -z faces' addresses (bits 0-21)
(defconstant +r-tex-shadow+ #x08b)      ; orthographic (bit 0), the bias (bits 1-23)
(defconstant +r-tex0-format+ #x08e)
(defconstant +r-tex1+ #x091)
(defconstant +r-tex1-format+ #x096)
(defconstant +r-tex2+ #x099)
(defconstant +r-tex2-format+ #x09e)
(defconstant +r-proctex+ #x0a8)          ; clamps, combiners, separate alpha, noise, shifts
(defconstant +r-proctex-noise-u+ #x0a9)  ; amplitude (signed 16 bits), phase (float16)
(defconstant +r-proctex-noise-v+ #x0aa)
(defconstant +r-proctex-noise-freq+ #x0ab) ; u, v (float16)
(defconstant +r-proctex-lut+ #x0ac)      ; filter, levels, width
(defconstant +r-proctex-lut-offset+ #x0ad) ; the colour table's offset per level
(defconstant +r-proctex-lut-config+ #x0af)
(defconstant +r-proctex-lut-data+ #x0b0) ; 8 words
(defconstant +r-tev0+ #x0c0)            ; stages at c0 c8 d0 d8 f0 f8: sources, operands, ops, constant, scale
(defconstant +r-fog-mode+ #x0e0)        ; also the combiner buffer's update bits (8-11 colour, 12-15 alpha)
(defconstant +r-fog-color+ #x0e1)
(defconstant +r-fog-lut-offset+ #x0e6)
(defconstant +r-fog-lut-data+ #x0e8)    ; 8 words
(defconstant +r-tev-buffer-color+ #x0fd)
(defconstant +r-om-mode+ #x100)         ; fragment operation mode (bits 0-1), blend or logic op (bit 8)
(defconstant +r-om-blend+ #x101)
(defconstant +r-om-logic+ #x102)
(defconstant +r-om-blend-const+ #x103)
(defconstant +r-om-alpha-test+ #x104)
(defconstant +r-om-stencil+ #x105)
(defconstant +r-om-stencil-op+ #x106)
(defconstant +r-om-depth-color+ #x107)  ; depth test and function, colour and depth write masks
(defconstant +r-fb-color-read+ #x112)
(defconstant +r-fb-color-write+ #x113)
(defconstant +r-fb-depth-read+ #x114)
(defconstant +r-fb-depth-write+ #x115)
(defconstant +r-fb-depth-format+ #x116)
(defconstant +r-fb-color-format+ #x117)
(defconstant +r-fb-depth-addr+ #x11c)
(defconstant +r-fb-color-addr+ #x11d)
(defconstant +r-fb-size+ #x11e)
(defconstant +r-lighting-lut-config+ #x1c5)
(defconstant +r-lighting-disable+ #x1c6)
(defconstant +r-lighting-lut-data+ #x1c8) ; 8 words
(defconstant +r-attr-base+ #x200)
(defconstant +r-attr-format-lo+ #x201)
(defconstant +r-attr-format-hi+ #x202)
(defconstant +r-attr-loaders+ #x203)    ; 12 loaders of 3 words
(defconstant +r-index-array+ #x227)
(defconstant +r-num-vertices+ #x228)
(defconstant +r-use-gs+ #x229)
(defconstant +r-vertex-offset+ #x22a)
(defconstant +r-draw+ #x22e)
(defconstant +r-draw-indexed+ #x22f)
(defconstant +r-default-attr-index+ #x232)
(defconstant +r-default-attr-value+ #x233) ; 3 words
(defconstant +r-cmdbuf-size+ #x238)     ; 2 channels
(defconstant +r-cmdbuf-addr+ #x23a)
(defconstant +r-cmdbuf-trigger+ #x23c)
(defconstant +r-max-input-attr+ #x242)
(defconstant +r-gs-exclusive+ #x244)
(defconstant +r-gpu-mode+ #x245)
(defconstant +r-topology+ #x25e)
(defconstant +r-restart-primitive+ #x25f)
(defconstant +r-gs+ #x280)              ; the geometry shader unit's block, 0x30 words
(defconstant +r-vs+ #x2b0)              ; the vertex shader unit's block

;; offsets inside a shader unit's block (ShaderRegs)
(defconstant +sh-bool+ #x00)
(defconstant +sh-int+ #x01)             ; 4 words
(defconstant +sh-input-config+ #x09)
(defconstant +sh-main-offset+ #x0a)
(defconstant +sh-attr-map-low+ #x0b)
(defconstant +sh-attr-map-high+ #x0c)
(defconstant +sh-output-mask+ #x0d)
(defconstant +sh-uniform-setup+ #x10)   ; index (bits 0-6), float32 (bit 31)
(defconstant +sh-uniform-value+ #x11)   ; 8 words
(defconstant +sh-program-offset+ #x1b)
(defconstant +sh-program-word+ #x1c)    ; 8 words
(defconstant +sh-opdesc-offset+ #x25)
(defconstant +sh-opdesc-word+ #x26)     ; 8 words

;;; results of a command list's run
(defconstant +pica-ok+ 0)
(defconstant +pica-unsupported+ 1)      ; a draw or setting not described yet (PICA-GPU-WHY)
(defconstant +pica-fault+ 2)            ; a jump to a list outside memory

;;; why a list stopped or a draw was not drawn (PICA-GPU-WHY), each said once (cmd.lisp, PICA-SAY-WHY)
(defconstant +gwhy-none+ 0)
(defconstant +gwhy-geometry+ 1)         ; a draw through the geometry shader
(defconstant +gwhy-lighting+ 2)         ; (no longer refused: fragment lighting's shadows and bump maps are drawn)
(defconstant +gwhy-proctex+ 3)          ; the procedural texture unit (3) on (no longer refused: proctex.lisp)
(defconstant +gwhy-cube+ 4)             ; a shadow cube texture in unit 0 (sampled as a 2D texture)
(defconstant +gwhy-texformat+ 5)        ; a texture format the presenter cannot sample as it is (ETC1, I4, A4)
(defconstant +gwhy-list+ 6)             ; a command list larger than the limit
(defconstant +gwhy-shader+ 7)           ; a vertex shader the CPU path refused (DST, LITP)
(defconstant +gwhy-count+ 8)

(defconstant +pica-vertex-words+ 24)    ; pos 4, quat 4, color 4, tc0 2, tc1 2, tc0.w, -, view 3, -, tc2 2
(defconstant +pica-batch-vertices+ 3072) ; 1024 triangles
(defconstant +pica-shader-limit+ 65536) ; steps of one vertex's run

(defconstant +f32-one+ #x3F800000)

;; the vertex batch of draw.lisp: triangles after the vertex shader and the primitive assembler

(defstruct (pica-batch (:conc-name pb-))
  (words (make-array (* 3072 24) :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (73728)))
  (count 0 :type (unsigned-byte 32))    ; vertices, a multiple of 3
  ;; the primitive assembler's two kept vertices
  (kept (make-array 48 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (48)))
  ;; the vertex being formed
  (vertex (make-array 24 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (24)))
  (triangles 0 :type (unsigned-byte 32)))

;;; ---- the state ----------------------------------------------------------------------------------

(defstruct (pica-gpu (:conc-name pg-))
  (regs (make-array #x300 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (#x300)))
  (vs (make-pica) :type pica)
  (gs (make-pica) :type pica)
  ;; the float uniform being assembled, per unit (PackedAttribute): 3 float24 words or 4 f32 words
  (vs-queue (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (vs-queued 0 :type (unsigned-byte 8))
  (gs-queue (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (gs-queued 0 :type (unsigned-byte 8))
  (vs-version 0 :type (unsigned-byte 32)) ; counts the vertex program's code and descriptor uploads
  ;; the tables: lighting (24 of 256), fog (128), procedural texture (noise, maps, colours)
  (lut-light (make-array 6144 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (6144)))
  (lut-fog (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (lut-proctex (make-array 896 :element-type '(unsigned-byte 32) :initial-element 0) ; noise 0, colour map 128,
   :type (simple-array (unsigned-byte 32) (896)))                                    ; alpha map 256, colour 384, diff 640
  (lut-writes 0 :type (unsigned-byte 32))
  ;; the default attributes (16 vec4s of f32) and immediate mode
  (default-attr (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (64)))
  (imm-queue (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) ; 3 used
   :type (simple-array (unsigned-byte 32) (4)))
  (imm-queued 0 :type (unsigned-byte 8))
  (imm-attr 0 :type (unsigned-byte 8))  ; the attribute of the vertex being formed
  (imm-vertex (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (64)))
  (imm-reset 1 :type (unsigned-byte 1)) ; the next immediate vertex starts a new batch
  (imm-given 0 :type (unsigned-byte 1)) ; vertices given that the presenter has not drawn yet
  (imm-vertices 0 :type (unsigned-byte 32))
  ;; the primitive assembler (PrimitiveAssembler): kept across draws, reset by topology and restart writes
  (asm-index 0 :type (unsigned-byte 2))
  (asm-strip-ready 0 :type (unsigned-byte 1))
  (asm-winding 0 :type (unsigned-byte 1))
  (asm-topology 0 :type (unsigned-byte 2))
  ;; the list being run
  (list-addr 0 :type (unsigned-byte 32)) ; physical
  (list-words 0 :type (unsigned-byte 32))
  (list-index 0 :type (unsigned-byte 32))
  (jumped 0 :type (unsigned-byte 1))    ; a command buffer trigger replaced the list
  (stop 0 :type (unsigned-byte 1))      ; an interrupt with autostop stopped it
  (result 0 :type (unsigned-byte 8))    ; +pica-ok+ ...
  (stop-register 0 :type (unsigned-byte 32))
  (why 0 :type (unsigned-byte 8))       ; +gwhy-...+ of the last refusal
  (said 0 :type (unsigned-byte 32))     ; the refusals said, a bit each
  (refused (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0) ; counted per reason
   :type (simple-array (unsigned-byte 32) (8)))
  ;; the GSP interrupts raised since the caller last took them (bit = GSP's number: 5 P3D)
  (irq 0 :type (unsigned-byte 8))
  (draws 0 :type (unsigned-byte 32))
  (batch (make-pica-batch) :type pica-batch)
  (gfx-indexed 0 :type (unsigned-byte 1)) ; what the batch came from: a draw (indexed or not) or immediate mode
  (gfx-vertices 0 :type (unsigned-byte 32))
  (lists 0 :type (unsigned-byte 32))
  (gfx (make-gfx) :type gfx))

(defun pica-gpu-init (g)
  "the registers as GSP sets them up (PicaCore::InitializeRegs) [SCARLETNX]"
  (declare (type pica-gpu g))
  (dotimes (i #x300) (setf (aref (pg-regs g) i) 0))
  (pica-reset (pg-vs g))
  (pica-reset (pg-gs g))
  (setf (pica-geometry (pg-gs g)) 1)
  (setf (aref (pg-regs g) +r-irq-autostop+) 1
        (aref (pg-regs g) +r-irq-mask+) #xFFFFFFF0
        ;; older libctru did not set it up; hardware has it from earlier software
        (aref (pg-regs g) +r-irq-compare+) #x12345678
        ;; GS max input index 1, VS mode, as one game expects (Azahar)
        (aref (pg-regs g) (+ +r-gs+ +sh-input-config+)) (logior 1 (ash #xA0 24)))
  (setf (pg-imm-reset g) 1 (pg-imm-given g) 0 (pg-imm-queued g) 0 (pg-imm-attr g) 0
        (pg-vs-queued g) 0 (pg-gs-queued g) 0 (pg-irq g) 0 (pg-said g) 0)
  nil)

(defmacro pg-reg (g index) `(aref (pg-regs ,g) ,index))
