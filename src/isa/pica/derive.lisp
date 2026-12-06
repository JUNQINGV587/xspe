;;;; derive.lisp - the PICA200's registers as the abstract graphics state of a draw.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; PICA-DERIVE sets PG-GFX from the registers before a batch of triangles
;;;; goes to the presenter (draw.lisp). The batch's vertices are the vertex
;;;; shader's outputs through the output map (+pica-vertex-words+ words:
;;;; clip-space position, quaternion, colour, texture coordinates 0-2, tc0's
;;;; w, view), assembled into a triangle list. What each register means is
;;;; [SCARLETNX] (raster.c, which follows Azahar's software rasterizer)
;;;; [AZAHAR] (regs_rasterizer.h, regs_texturing.h, regs_framebuffer.h)
;;;; [3DBREW] *(unverified)*:
;;;;
;;;;   rasterizer  CULL_MODE (0 none, 1 keep clockwise, 2 keep counter-
;;;;               clockwise, 3 none); the viewport (half sizes in float24,
;;;;               the corner signed 10-bit x and y); depth = z/w * DEPTH_RANGE
;;;;               + DEPTH_NEAR, z/w in [-1, 0] (clipping keeps 0 >= z >= -w):
;;;;               the viewport's MIN-DEPTH is the depth of z/w = 0 and MAX-DEPTH
;;;;               that of z/w = -1, so a presenter draws -z (DEPTHMAP_ENABLE 0
;;;;               is W-buffering: not described yet, drawn as z-buffering);
;;;;               the scissor (mode 3 inside it, 1 outside it: drawn as
;;;;               none, 0 none; x2 and y2 inclusive)
;;;;   textures    units 0-2 (TEX_MAIN bits 0-2), each: border colour, size,
;;;;               parameters (mag filter bit 1, min filter bit 2, wrap t bits
;;;;               8-10, wrap s 12-14, mip filter bit 24, type 28-30 in unit
;;;;               0), levels, the address in 8-byte units, the format; unit
;;;;               2 reads texture coordinate 1 with TEX_MAIN bit 13 (CONTROL
;;;;               1); unit 3 is the procedural texture (PROCTEX: proctex.lisp).
;;;;               Rows from the bottom: layout tile8
;;;;   combiners   the six TEV stages (sources, operands, operations,
;;;;               constant, scales), the buffer's first colour and which
;;;;               stages update it (FOG_MODE bits 8-11 colour, 12-15 alpha)
;;;;   fog         FOG_MODE 5: fog by the fog LUT, FOG_COLOR, the depth
;;;;               flipped by bit 16 (3, gas, is not described yet: no fog)
;;;;   output      alpha test, stencil (D24S8 only), depth test and write, the
;;;;               colour write mask, blending or a logic op (OM_MODE bit 8);
;;;;               the writes need FB_COLOR_WRITE and FB_DEPTH_WRITE as well
;;;;   targets     the colour buffer (format, address), the depth buffer,
;;;;               FB_SIZE (width, height - 1): tile8 layout, pitch the width
;;;;
;;;; Fragment lighting (LIGHTING_DISABLE bit 0 clear) goes to LIGHTING and
;;;; LIGHT [SCARLETNX] (src/3ds/gpu/lighting.c, from Azahar's sw_lighting.cpp);
;;;; its shadows and bump maps are not described yet: counted
;;;; (PICA-REFUSE), the light drawn without them.

(in-package :isa.pica)

(defun pica-f24 (raw)
  "the float24 RAW as a single float"
  (declare (type u32 raw))
  (bits-f32 (pica-f24->f32 (ldb (byte 24 0) raw))))

(defun pica-gfx-compare (f)
  "the gfx compare-op of PICA comparison F (never always equal not-equal less less-equal greater greater-equal)"
  (declare (type u32 f))
  (case (ldb (byte 3 0) f)
    (0 (gfx-code compare-op never)) (1 (gfx-code compare-op always)) (2 (gfx-code compare-op equal))
    (3 (gfx-code compare-op not-equal)) (4 (gfx-code compare-op less)) (5 (gfx-code compare-op less-or-equal))
    (6 (gfx-code compare-op greater)) (otherwise (gfx-code compare-op greater-or-equal))))

(defun pica-logic-op (op)
  "the gfx logic-op of PICA logic op OP (clear and and-reverse copy set copy-inverted noop invert nand or nor
   xor equiv and-inverted or-reverse or-inverted)"
  (declare (type u32 op))
  (case (ldb (byte 4 0) op)
    (0 (gfx-code logic-op clear)) (1 (gfx-code logic-op and)) (2 (gfx-code logic-op and-reverse))
    (3 (gfx-code logic-op copy)) (4 (gfx-code logic-op set)) (5 (gfx-code logic-op copy-inverted))
    (6 (gfx-code logic-op no-op)) (7 (gfx-code logic-op invert)) (8 (gfx-code logic-op nand))
    (9 (gfx-code logic-op or)) (10 (gfx-code logic-op nor)) (11 (gfx-code logic-op xor))
    (12 (gfx-code logic-op equivalent)) (13 (gfx-code logic-op and-inverted)) (14 (gfx-code logic-op or-reverse))
    (otherwise (gfx-code logic-op or-inverted))))

(defun pica-blend-factor (f)
  "the gfx blend-factor of PICA factor F: the same order as Vulkan's up to source alpha saturate (14); an
   unknown one reads the source, as Azahar"
  (declare (type u32 f))
  (if (<= f 14) f (gfx-code blend-factor src-color)))

(defun pica-wrap (m)
  "the gfx address-mode of PICA wrap mode M (clamp to edge, to border, repeat, mirrored repeat; 4 and 5 their
   variants, 6 and 7 repeat)"
  (declare (type u32 m))
  (case (ldb (byte 3 0) m)
    ((0 4) (gfx-code address-mode clamp-to-edge)) ((1 5) (gfx-code address-mode clamp-to-border))
    (3 (gfx-code address-mode mirrored-repeat)) (otherwise (gfx-code address-mode repeat))))

(defun pica-env-source (s)
  "the gfx env-source of TEV source S (4 bits)"
  (declare (type u32 s))
  (case s
    (0 (gfx-code env-source shade)) (1 (gfx-code env-source lit-primary)) (2 (gfx-code env-source lit-secondary))
    (3 (gfx-code env-source texture0)) (4 (gfx-code env-source texture1)) (5 (gfx-code env-source texture2))
    (6 (gfx-code env-source texture3)) (13 (gfx-code env-source buffer)) (14 (gfx-code env-source constant))
    (15 (gfx-code env-source previous)) (otherwise (gfx-code env-source zero))))

(defun pica-color-operand (m)
  "the gfx env-operand of TEV colour modifier M (4 bits); the unassigned ones read zero"
  (declare (type u32 m))
  (case m
    (0 (gfx-code env-operand color)) (1 (gfx-code env-operand one-minus-color))
    (2 (gfx-code env-operand alpha)) (3 (gfx-code env-operand one-minus-alpha))
    (4 (gfx-code env-operand red)) (5 (gfx-code env-operand one-minus-red))
    (8 (gfx-code env-operand green)) (9 (gfx-code env-operand one-minus-green))
    (12 (gfx-code env-operand blue)) (13 (gfx-code env-operand one-minus-blue))
    (otherwise (gfx-code env-operand zero))))

(defun pica-alpha-operand (m)
  "the gfx env-operand of TEV alpha modifier M (3 bits): alpha, red, green, blue, each also as 1 - it"
  (declare (type u32 m))
  (case (ldb (byte 3 0) m)
    (0 (gfx-code env-operand alpha)) (1 (gfx-code env-operand one-minus-alpha))
    (2 (gfx-code env-operand red)) (3 (gfx-code env-operand one-minus-red))
    (4 (gfx-code env-operand green)) (5 (gfx-code env-operand one-minus-green))
    (6 (gfx-code env-operand blue)) (otherwise (gfx-code env-operand one-minus-blue))))

(defun pica-env-op (op)
  "the gfx env-op of TEV operation OP; an unknown one (10-15) gives zero: replace of a zero operand"
  (declare (type u32 op))
  (if (< op 10) op (gfx-code env-op replace)))

(defun pica-scale (s)
  "a TEV scale field: 1, 2, 4 (3 is 1)"
  (declare (type u32 s))
  (case (ldb (byte 2 0) s) (1 2) (2 4) (otherwise 1)))

(defun pica-derive-stage (g gfx s)
  "TEV stage S (0-5) into ENV-STAGE S"
  (declare (type pica-gpu g) (type gfx gfx) (type u32 s))
  (let* ((at (case s (0 #x0c0) (1 #x0c8) (2 #x0d0) (3 #x0d8) (4 #x0f0) (otherwise #x0f8)))
         (src (pg-reg g at)) (mods (pg-reg g (+ at 1))) (ops (pg-reg g (+ at 2)))
         (cs0 (ldb (byte 4 0) src)) (cs1 (ldb (byte 4 4) src)) (cs2 (ldb (byte 4 8) src))
         (config (pg-reg g +r-fog-mode+)) (cop (ldb (byte 4 0) ops)) (aop (ldb (byte 4 16) ops)))
    ;; stage 0's "previous" in colour sources 0 and 1 reads source 2 instead [SCARLETNX] (tev)
    (when (= s 0)
      (when (= cs0 15) (setq cs0 cs2))
      (when (= cs1 15) (setq cs1 cs2)))
    (setf (gs env-stage s color-source0) (pica-env-source cs0)
          (gs env-stage s color-source1) (pica-env-source cs1)
          (gs env-stage s color-source2) (pica-env-source cs2)
          (gs env-stage s alpha-source0) (pica-env-source (ldb (byte 4 16) src))
          (gs env-stage s alpha-source1) (pica-env-source (ldb (byte 4 20) src))
          (gs env-stage s alpha-source2) (pica-env-source (ldb (byte 4 24) src))
          (gs env-stage s color-operand0) (if (< cop 10) (pica-color-operand (ldb (byte 4 0) mods))
                                              (gfx-code env-operand zero))
          (gs env-stage s color-operand1) (pica-color-operand (ldb (byte 4 4) mods))
          (gs env-stage s color-operand2) (pica-color-operand (ldb (byte 4 8) mods))
          (gs env-stage s alpha-operand0) (if (< aop 10) (pica-alpha-operand (ldb (byte 3 12) mods))
                                              (gfx-code env-operand zero))
          (gs env-stage s alpha-operand1) (pica-alpha-operand (ldb (byte 3 16) mods))
          (gs env-stage s alpha-operand2) (pica-alpha-operand (ldb (byte 3 20) mods))
          (gs env-stage s color-op) (pica-env-op cop)
          (gs env-stage s alpha-op) (pica-env-op aop)
          (gs env-stage s constant) (pg-reg g (+ at 3))
          (gs env-stage s color-scale) (pica-scale (ldb (byte 2 0) (pg-reg g (+ at 4))))
          (gs env-stage s alpha-scale) (pica-scale (ldb (byte 2 16) (pg-reg g (+ at 4))))
          (gs env-stage s buffer-color) (if (< s 4) (ldb (byte 1 (+ 8 s)) config) 0)
          (gs env-stage s buffer-alpha) (if (< s 4) (ldb (byte 1 (+ 12 s)) config) 0)))
  nil)

(defun pica-derive-proctex (g gfx)
  "the procedural texture (TEX_MAIN bit 3; its coordinates bits 8-9) into PROCTEX: the registers #xA8-#xAD
   as Azahar's TexturingRegs lays them out [AZAHAR] *(unverified)*: #xA8 u clamp 0-2, v clamp 3-5, colour
   combiner 6-9, alpha combiner 10-13, separate alpha 14, noise 15, u shift 16-17, v shift 18-19; #xA9 and
   #xAA the noise's amplitude (signed, bits 0-15) and phase (float16, 16-31); #xAB its frequencies (float16:
   u 0-15, v 16-31); #xAC the filter 0-2 and the width 11-18; #xAD level 0's offset 0-7"
  (declare (type pica-gpu g) (type gfx gfx))
  (let ((main (pg-reg g +r-tex-main+)) (pt (pg-reg g +r-proctex+)) (nu (pg-reg g +r-proctex-noise-u+))
        (nv (pg-reg g +r-proctex-noise-v+)) (nf (pg-reg g +r-proctex-noise-freq+)) (lut (pg-reg g +r-proctex-lut+))
        (filter (ldb (byte 3 0) (pg-reg g +r-proctex-lut+))))
    (declare (type u32 main pt nu nv nf lut filter))
    (setf (gs proctex enable) (ldb (byte 1 3) main)
          (gs proctex coordinate) (min 2 (ldb (byte 2 8) main))
          (gs proctex u-clamp) (ldb (byte 3 0) pt) (gs proctex v-clamp) (ldb (byte 3 3) pt)
          (gs proctex color-combiner) (ldb (byte 4 6) pt) (gs proctex alpha-combiner) (ldb (byte 4 10) pt)
          (gs proctex separate-alpha) (ldb (byte 1 14) pt) (gs proctex noise) (ldb (byte 1 15) pt)
          (gs proctex u-shift) (ldb (byte 2 16) pt) (gs proctex v-shift) (ldb (byte 2 18) pt)
          (gs proctex u-amplitude) (float (sext 16 (ldb (byte 16 0) nu)) 1.0)
          (gs proctex v-amplitude) (float (sext 16 (ldb (byte 16 0) nv)) 1.0)
          (gs proctex u-phase) (bits-f32 (pica-f16->f32 (ldb (byte 16 16) nu)))
          (gs proctex v-phase) (bits-f32 (pica-f16->f32 (ldb (byte 16 16) nv)))
          (gs proctex u-frequency) (bits-f32 (pica-f16->f32 (ldb (byte 16 0) nf)))
          (gs proctex v-frequency) (bits-f32 (pica-f16->f32 (ldb (byte 16 16) nf)))
          ;; linear for Linear, LinearMipmapNearest, LinearMipmapLinear (1, 3, 5)
          (gs proctex filter) (if (or (= filter 1) (= filter 3) (= filter 5)) 1 0)
          (gs proctex width) (ldb (byte 8 11) lut)
          (gs proctex offset) (ldb (byte 8 0) (pg-reg g +r-proctex-lut-offset+))))
  nil)

(defun pica-derive-texture (g gfx u)
  "texture unit U (0-2) into TEXTURE U and SAMPLER U"
  (declare (type pica-gpu g) (type gfx gfx) (type u32 u))
  (let* ((at (case u (0 +r-tex0+) (1 +r-tex1+) (otherwise +r-tex2+)))
         (fmt (ldb (byte 4 0) (pg-reg g (case u (0 +r-tex0-format+) (1 +r-tex1-format+) (otherwise +r-tex2-format+)))))
         (border (pg-reg g at)) (size (pg-reg g (+ at 1))) (param (pg-reg g (+ at 2))) (lod (pg-reg g (+ at 3)))
         (address (* 8 (ldb (byte 28 0) (pg-reg g (+ at 4)))))
         (type (if (= u 0) (ldb (byte 3 28) param) 0))
         (on (if (and (logbitp u (pg-reg g +r-tex-main+)) (/= address 0) (/= type 5)) 1 0))
         (mip (ldb (byte 1 24) param)))
    ;; the kind: 0 2D, 1 cube, 2 shadow 2D, 3 projected 2D, 4 shadow cube, 5 off [SCARLETNX] (raster.c
    ;; texture_color); a shadow cube is not drawn as one yet
    (when (and (= on 1) (= type 4)) (pica-refuse g +gwhy-cube+))
    (setf (gs texture u enable) on
          (gs texture u kind) (case type
                                (1 (gfx-code texture-kind cube))
                                (2 (gfx-code texture-kind d2-shadow))
                                (otherwise (gfx-code texture-kind d2)))
          (gs texture u format) (pica-texture-format fmt)
          (gs texture u address) address
          (gs texture u layout) (gfx-code texture-layout tile8)
          (gs texture u width) (ldb (byte 11 16) size)
          (gs texture u height) (ldb (byte 11 0) size)
          (gs texture u pitch) (ldb (byte 11 16) size)
          (gs texture u levels) (+ 1 (ldb (byte 4 16) lod))
          ;; CONTROL: unit 2's coordinates are texture coordinate 1's (bit 0); unit 0's coordinates are
          ;; divided by w (bit 1: projected, or a shadow texture's that is not orthographic)
          (gs texture u control) (logior (if (and (= u 2) (logbitp 13 (pg-reg g +r-tex-main+))) 1 0)
                                         (if (or (= type 3) (and (= type 2) (not (logbitp 0 (pg-reg g +r-tex-shadow+)))))
                                             2 0))
          (gs sampler u address-u) (pica-wrap (ldb (byte 3 12) param))
          (gs sampler u address-v) (pica-wrap (ldb (byte 3 8) param))
          ;; a shadow texture's texels are words, not colours: nearest ([SCARLETNX] raster.c samples it so)
          (gs sampler u mag-filter) (if (and (logbitp 1 param) (/= type 2)) (gfx-code filter linear) (gfx-code filter nearest))
          (gs sampler u min-filter) (if (and (logbitp 2 param) (/= type 2)) (gfx-code filter linear) (gfx-code filter nearest))
          (gs sampler u mipmap-mode) (if (= mip 1) (gfx-code mipmap-mode linear) (gfx-code mipmap-mode nearest))
          (gs sampler u min-lod) (float (ldb (byte 4 24) lod) 1.0)
          (gs sampler u max-lod) (float (ldb (byte 4 16) lod) 1.0)
          ;; the bias: a signed fixed point of 13 bits, 8 of them fractional [AZAHAR] (TexturingRegs'
          ;; TextureConfig lod.bias, / 256) *(unverified)*
          (gs sampler u lod-bias) (/ (float (sext 13 (ldb (byte 13 0) lod)) 1.0) 256.0)
          (gs sampler u border-r) (/ (float (ldb (byte 8 0) border) 1.0) 255.0)
          (gs sampler u border-g) (/ (float (ldb (byte 8 8) border) 1.0) 255.0)
          (gs sampler u border-b) (/ (float (ldb (byte 8 16) border) 1.0) 255.0)
          (gs sampler u border-a) (/ (float (ldb (byte 8 24) border) 1.0) 255.0))
    ;; unit 0's cube faces: +x at the unit's address, the others' bits 3-24 from #x86-#x8A and the rest from
    ;; +x's; the shadow bias, its register's bits 1-23 shifted left by one [SCARLETNX] (raster.c cube,
    ;; shadow_compare)
    (when (= u 0)
      (let ((main (ldb (byte 28 0) (pg-reg g (+ at 4)))))
        (declare (type u32 main))
        (dotimes (f 6)
          (setf (gs cube-face f address)
                (if (= f 0)
                    address
                    (* 8 (logior (logand main (lognot #x3FFFFF)) (ldb (byte 22 0) (pg-reg g (+ +r-tex-cube+ (- f 1))))))))))
      (setf (gs shadow-texture bias) (ash (ldb (byte 23 1) (pg-reg g +r-tex-shadow+)) 1))))
  nil)

(defun pica-light-color (w)
  "a light colour register (10-bit fields R G B at bits 20, 10, 0) as #x00BBGGRR"
  (declare (type u32 w))
  (logior (min 255 (ldb (byte 10 20) w)) (ash (min 255 (ldb (byte 10 10) w)) 8) (ash (min 255 (ldb (byte 10 0) w)) 16)))

(defun pica-fix13 (v)
  "a signed 1.1.11 fixed-point value (13 bits) as a single float"
  (declare (type u32 v))
  (let ((x (ldb (byte 13 0) v)))
    (/ (float (if (>= x 4096) (- (float x 1.0) 8192.0) (float x 1.0)) 1.0) 2047.0)))

(defun pica-lut-supported (config k)
  "factor K (0 d0, 1 d1, 2 spot, 3 fresnel, 4 rb, 5 rg, 6 rr) is in LUT configuration CONFIG [SCARLETNX]"
  (declare (type u32 config k))
  (case k
    (0 (/= config 1))
    (1 (not (or (= config 0) (= config 1) (= config 5))))
    (2 (not (or (= config 2) (= config 3))))
    (3 (not (or (= config 0) (= config 2) (= config 4))))
    (6 (/= config 3))
    (otherwise (or (= config 4) (= config 5) (= config 8)))))

(defun pica-derive-lighting (g gfx)
  "the lighting registers (#x140-#x1D9) into LIGHTING and LIGHT [SCARLETNX] (lighting.c)"
  (declare (type pica-gpu g) (type gfx gfx))
  (let* ((on (if (= (ldb (byte 1 0) (pg-reg g +r-lighting-disable+)) 0) 1 0))
         (c0 (pg-reg g #x1c3)) (c1 (pg-reg g #x1c4)) (config (ldb (byte 4 4) c0))
         (perm (pg-reg g #x1d9)) (order 0) (enable 0) (absolute 0) (abs-reg (pg-reg g #x1d0)))
    (declare (type u32 c0 c1 config perm order enable absolute abs-reg))
    (dotimes (i 8) (setq order (logior order (ash (ldb (byte 3 (* 4 i)) perm) (* 3 i)))))
    ;; the factors' enables: bit 16 d0, 17 d1, 19 fresnel, 20 rr, 21 rg, 22 rb off; spot per light
    (dotimes (k 7)
      (let ((off (case k (0 (ldb (byte 1 16) c1)) (1 (ldb (byte 1 17) c1)) (2 0) (3 (ldb (byte 1 19) c1))
                   (4 (ldb (byte 1 22) c1)) (5 (ldb (byte 1 21) c1)) (otherwise (ldb (byte 1 20) c1)))))
        (when (and (= off 0) (pica-lut-supported config k)) (setq enable (logior enable (ash 1 k))))
        (when (= (ldb (byte 1 (+ 1 (* 4 k))) abs-reg) 0) (setq absolute (logior absolute (ash 1 k))))))
    (setf (gs lighting enable) on
          (gs lighting count) (+ 1 (ldb (byte 3 0) (pg-reg g #x1c2)))
          (gs lighting order) order (gs lighting config) config
          (gs lighting ambient) (pica-light-color (pg-reg g #x1c0))
          (gs lighting fresnel) (ldb (byte 2 2) c0) (gs lighting clamp-highlights) (ldb (byte 1 27) c0)
          (gs lighting lut-enable) enable (gs lighting lut-input) (logand (pg-reg g #x1d1) #x7777777)
          (gs lighting lut-absolute) absolute (gs lighting lut-scale) (logand (pg-reg g #x1d2) #x7777777)
          ;; shadows and bump maps: config0 bit 0 the shadow on, 16-19 primary, secondary, invert, alpha,
          ;; 22-23 the bump map's unit, 24-25 the shadow's, 28-29 the bump mode, 30 no renormalization;
          ;; config1 bits 0-7 a light's shadow off [SCARLETNX] (lighting.c snx_ctr_lighting)
          (gs lighting shadow) (ldb (byte 1 0) c0) (gs lighting bump) (ldb (byte 2 28) c0)
          (gs lighting shadow-select) (ldb (byte 2 24) c0) (gs lighting shadow-mode) (ldb (byte 4 16) c0)
          (gs lighting bump-select) (ldb (byte 2 22) c0) (gs lighting bump-renorm) (- 1 (ldb (byte 1 30) c0)))
    (dotimes (n 8)
      (let ((at (+ #x140 (* 16 n))))
        (declare (type u32 at))
        (setf (gs light n specular0) (pica-light-color (pg-reg g at))
              (gs light n specular1) (pica-light-color (pg-reg g (+ at 1)))
              (gs light n diffuse) (pica-light-color (pg-reg g (+ at 2)))
              (gs light n ambient) (pica-light-color (pg-reg g (+ at 3)))
              (gs light n x) (bits-f32 (pica-f16->f32 (ldb (byte 16 0) (pg-reg g (+ at 4)))))
              (gs light n y) (bits-f32 (pica-f16->f32 (ldb (byte 16 16) (pg-reg g (+ at 4)))))
              (gs light n z) (bits-f32 (pica-f16->f32 (ldb (byte 16 0) (pg-reg g (+ at 5)))))
              (gs light n spot-x) (pica-fix13 (pg-reg g (+ at 6)))
              (gs light n spot-y) (pica-fix13 (ldb (byte 13 16) (pg-reg g (+ at 6))))
              (gs light n spot-z) (pica-fix13 (pg-reg g (+ at 7)))
              (gs light n directional) (ldb (byte 1 0) (pg-reg g (+ at 9)))
              (gs light n two-sided) (ldb (byte 1 1) (pg-reg g (+ at 9)))
              (gs light n geometric0) (ldb (byte 1 2) (pg-reg g (+ at 9)))
              (gs light n geometric1) (ldb (byte 1 3) (pg-reg g (+ at 9)))
              (gs light n spot) (if (and (not (logbitp (+ 8 n) c1)) (pica-lut-supported config 2)) 1 0)
              (gs light n distance) (if (logbitp (+ 24 n) c1) 0 1)
              (gs light n shadow) (if (logbitp n c1) 0 1)
              (gs light n distance-bias) (bits-f32 (pica-f20->f32 (ldb (byte 20 0) (pg-reg g (+ at 10)))))
              (gs light n distance-scale) (bits-f32 (pica-f20->f32 (ldb (byte 20 0) (pg-reg g (+ at 11))))))))
    nil))

(defun pica-derive (g)
  "PG-GFX from the registers: the state the batch's triangles are drawn with"
  (declare (type pica-gpu g))
  (let* ((gfx (pg-gfx g))
         (fbsize (pg-reg g +r-fb-size+)) (w (ldb (byte 11 0) fbsize)) (h (+ 1 (ldb (byte 10 12) fbsize)))
         (cfmt (pica-fb-color-format (ldb (byte 3 16) (pg-reg g +r-fb-color-format+))))
         (zfmt (ldb (byte 2 0) (pg-reg g +r-fb-depth-format+)))
         (color-write (if (/= (ldb (byte 4 0) (pg-reg g +r-fb-color-write+)) 0) 1 0))
         (depth-write (if (/= (ldb (byte 2 0) (pg-reg g +r-fb-depth-write+)) 0) 1 0))
         (om (pg-reg g +r-om-depth-color+)) (st (pg-reg g +r-om-stencil+)) (sop (pg-reg g +r-om-stencil-op+))
         (stencil (if (and (logbitp 0 st) (= zfmt 3)) 1 0))
         (corner (pg-reg g +r-viewport-corner+))
         (cx (ldb (byte 10 0) corner)) (cy (ldb (byte 10 16) corner))
         (hx (pica-f24 (pg-reg g +r-viewport-x+))) (hy (pica-f24 (pg-reg g +r-viewport-y+)))
         (dscale (pica-f24 (pg-reg g +r-depth-range+))) (doffset (pica-f24 (pg-reg g +r-depth-near+)))
         (cull (ldb (byte 2 0) (pg-reg g +r-cull+)))
         (scissor (ldb (byte 2 0) (pg-reg g +r-scissor-mode+)))
         (s1 (pg-reg g +r-scissor-1+)) (s2 (pg-reg g +r-scissor-2+))
         (blend (pg-reg g +r-om-blend+)) (bconst (pg-reg g +r-om-blend-const+))
         (at (pg-reg g +r-om-alpha-test+)) (fog (pg-reg g +r-fog-mode+)))
    (declare (type u32 w h cfmt zfmt cx cy))
    (pica-derive-lighting g gfx)
    (pica-derive-proctex g gfx)
    ;; what is drawn
    (setf (gs primitive topology) (gfx-code topology triangle-list) (gs primitive restart) 0
          (gs program (gfx-code shade-stage vertex) identity) (pg-vs-version g) (gs program (gfx-code shade-stage fragment) identity) 0
          (gs raster cull-mode) (if (or (= cull 0) (= cull 3)) (gfx-code cull-mode none) (gfx-code cull-mode back))
          (gs raster front-face) (if (= cull 1) (gfx-code front-face clockwise) (gfx-code front-face counter-clockwise))
          (gs raster depth-clamp) 1)
    ;; the viewport: corner (signed 10 bits) and twice the half sizes
    (setf (gs viewport count) 1
          (gs viewport 0 x) (float (if (>= cx 512) (- cx 1024) cx) 1.0)
          (gs viewport 0 y) (float (if (>= cy 512) (- cy 1024) cy) 1.0)
          (gs viewport 0 width) (* 2.0 hx) (gs viewport 0 height) (* 2.0 hy)
          (gs viewport 0 min-depth) doffset (gs viewport 0 max-depth) (- doffset dscale))
    (setf (gs scissor count) 1)
    (if (= scissor 3)
        (let ((x1 (ldb (byte 10 0) s1)) (y1 (ldb (byte 10 16) s1))
              (x2 (+ 1 (ldb (byte 10 0) s2))) (y2 (+ 1 (ldb (byte 10 16) s2))))
          (declare (type u32 x1 y1 x2 y2))
          (setf (gs scissor 0 x) x1 (gs scissor 0 y) y1
                (gs scissor 0 width) (if (> x2 x1) (- x2 x1) 0) (gs scissor 0 height) (if (> y2 y1) (- y2 y1) 0)))
        (setf (gs scissor 0 x) 0 (gs scissor 0 y) 0 (gs scissor 0 width) w (gs scissor 0 height) h))
    ;; targets
    (setf (gs color-target count) 1 (gs blend count) 1
          (gs color-target 0 format) (pica-color-format cfmt)
          (gs attachment 0 address) (* 8 (ldb (byte 28 0) (pg-reg g +r-fb-color-addr+)))
          (gs attachment 0 pitch) w (gs attachment 0 layout) (gfx-code texture-layout tile8)
          (gs depth-target format) (pica-depth-format zfmt)
          (gs depth-target stencil-format) (if (= zfmt 3) (pica-depth-format zfmt) 0)
          (gs depth-attachment address) (* 8 (ldb (byte 28 0) (pg-reg g +r-fb-depth-addr+)))
          (gs depth-attachment pitch) w (gs depth-attachment layout) (gfx-code texture-layout tile8)
          (gs pass width) w (gs pass height) h)
    ;; textures and combiners
    (dotimes (u 3) (pica-derive-texture g gfx u))
    (setf (gs env-stage count) 6 (gs env-buffer color) (pg-reg g +r-tev-buffer-color+))
    (dotimes (s 6) (pica-derive-stage g gfx s))
    ;; fog by the LUT
    (setf (gs fog enable) (if (= (ldb (byte 3 0) fog) 5) 1 0)
          (gs fog source) (gfx-code fog-source depth-lut)
          (gs fog r) (ldb (byte 8 0) (pg-reg g +r-fog-color+)) (gs fog g) (ldb (byte 8 8) (pg-reg g +r-fog-color+))
          (gs fog b) (ldb (byte 8 16) (pg-reg g +r-fog-color+))
          (gs fog-depth flip) (ldb (byte 1 16) fog))
    (dotimes (i 128)
      (let ((e (aref (pg-lut-fog g) i)))
        (setf (gs fog-lut i value) (ldb (byte 11 13) e)
              (gs fog-lut i delta) (let ((d (ldb (byte 13 0) e))) (if (>= d 4096) (- d 8192) d)))))
    ;; per-fragment operations
    (setf (gs alpha-test enable) (ldb (byte 1 0) at)
          (gs alpha-test compare) (pica-gfx-compare (ldb (byte 3 4) at))
          (gs alpha-test reference) (/ (float (ldb (byte 8 8) at) 1.0) 255.0)
          (gs depth test) (if (and (logbitp 0 om) (/= zfmt 1)) 1 0)
          (gs depth compare) (pica-gfx-compare (ldb (byte 3 4) om))
          (gs depth write) (if (and (logbitp 12 om) (= depth-write 1)) 1 0)
          (gs stencil test) stencil)
    (dotimes (face 2)
      (setf (gs stencil-face face compare) (pica-gfx-compare (ldb (byte 3 4) st))
            (gs stencil-face face write-mask) (if (= depth-write 1) (ldb (byte 8 8) st) 0)
            (gs stencil-face face reference) (ldb (byte 8 16) st)
            (gs stencil-face face compare-mask) (ldb (byte 8 24) st)
            (gs stencil-face face fail-op) (ldb (byte 3 0) sop)
            (gs stencil-face face depth-fail-op) (ldb (byte 3 4) sop)
            (gs stencil-face face pass-op) (ldb (byte 3 8) sop)))
    (let ((blending (ldb (byte 1 8) (pg-reg g +r-om-mode+))))
      (setf (gs blend 0 enable) blending
            (gs blend 0 color-op) (min 4 (ldb (byte 3 0) blend))
            (gs blend 0 alpha-op) (min 4 (ldb (byte 3 8) blend))
            (gs blend 0 src-color) (pica-blend-factor (ldb (byte 4 16) blend))
            (gs blend 0 dst-color) (pica-blend-factor (ldb (byte 4 20) blend))
            (gs blend 0 src-alpha) (pica-blend-factor (ldb (byte 4 24) blend))
            (gs blend 0 dst-alpha) (pica-blend-factor (ldb (byte 4 28) blend))
            (gs blend 0 write-mask) (if (= color-write 1) (ldb (byte 4 8) om) 0)
            (gs blend-constant r) (/ (float (ldb (byte 8 0) bconst) 1.0) 255.0)
            (gs blend-constant g) (/ (float (ldb (byte 8 8) bconst) 1.0) 255.0)
            (gs blend-constant b) (/ (float (ldb (byte 8 16) bconst) 1.0) 255.0)
            (gs blend-constant a) (/ (float (ldb (byte 8 24) bconst) 1.0) 255.0)
            (gs logic-op enable) (- 1 blending)
            (gs logic-op op) (pica-logic-op (pg-reg g +r-om-logic+)))))
  nil)
