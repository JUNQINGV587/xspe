;;;; combine.lisp - the NV2A's register combiners: the arithmetic of the RC-STAGE and RC-FINAL words.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pixel stage after the texture stages: up to 8 general combiner stages,
;;;; then the final combiner, over 16 registers of four floats ([XEMU]
;;;; psh_regs.h for the encodings; pgraph/glsl/psh.c, read for facts only,
;;;; for the arithmetic):
;;;;
;;;;   0 zero   1 c0   2 c1   3 fog   4 v0 (diffuse)   5 v1 (specular)
;;;;   8-11 t0-t3 (the texture stages)   12 r0   13 r1
;;;;   14 V1+R0 (the final combiner's sum)   15 E*F (its product)
;;;;
;;;; An input byte: register (bits 0-3), channel (bit 4: alpha; else RGB, or
;;;; blue in an alpha portion), mapping (bits 5-7) of each component x:
;;;;   0 max(0,x)   1 1 - clamp(x,0,1)   2 2max(0,x) - 1   3 1 - 2max(0,x)
;;;;   4 max(0,x) - 1/2   5 1/2 - max(0,x)   6 x   7 -x
;;;; An input word holds A (bits 24-31), B, C, D (bits 0-7). A stage's
;;;; portion (RGB, then alpha) computes AB = A*B or A.B (a dot product, RGB
;;;; only), CD = C*D or C.D, and their sum or mux (CD where r0.a's MSB, or
;;;; LSB of r0.a * 255, is set, else AB); each of the three through the
;;;; output mapping (identity, -1/2, *2, (x - 1/2)*2, *4, /2), clamped to
;;;; [-1, 1], to its destination register (0: discarded). The sum and mux take
;;;; AB and CD before their mapping. Both portions read before either writes;
;;;; the writes go RGB AB, CD, sum, then alpha AB, CD, sum; blue-to-alpha
;;;; copies AB's (or CD's) blue to its destination's alpha after its RGB.
;;;; c0 and c1 are stage 0's factors unless COMBINER_CONTROL's UNIQUE_C0 (bit
;;;; 4 of its flags) or UNIQUE_C1 (bit 8) gives each stage its own; the final
;;;; combiner reads the specular-fog factors. r0 starts as (0, 0, 0, t0.a) when
;;;; texture stage 0 is on, else (0, 0, 0, 1); r1 as 0.
;;;;
;;;; The final combiner: RGB = D + mix(C, B, A) = D + C (1 - A) + B A, alpha =
;;;; G (an alpha input); E and F (RGB inputs) make E*F, and V1+R0 is v1's and
;;;; r0's RGB (each complemented by final input word 1's bits 6 and 5),
;;;; clamped to [0, 1] by its bit 7, alpha 0. Without a final combiner
;;;; ([XEMU] writes no colour then) the result is refused by name.
;;;;
;;;; The lane functions are written in the vocabulary of src/core/shade.lisp,
;;;; so that a pair can cover them; the register file is a shading machine's
;;;; temporaries 0-15.

(in-package :isa.nv2a)

;;; ---- lane functions ------------------------------------------------------------------------------

(deflane rc-map-lane (x m)
  "an input mapping M (0-7) of the component X"
  (let ((p (if (= (flt :f32 0 x) 1) x 0)))
    (case m
      (0 p)
      (1 (fsub :f32 :rne (fconst :f32 1.0) (fsat x)))
      (2 (fsub :f32 :rne (fmul :f32 :rne (fconst :f32 2.0) p) (fconst :f32 1.0)))
      (3 (fadd :f32 :rne (fmul :f32 :rne (fconst :f32 -2.0) p) (fconst :f32 1.0)))
      (4 (fsub :f32 :rne p (fconst :f32 0.5)))
      (5 (fadd :f32 :rne (fneg :f32 p) (fconst :f32 0.5)))
      (6 x)
      (otherwise (fneg :f32 x)))))

(deflane rc-out-lane (x m)
  "an output mapping M (flags bits 3-5: 0 identity, 1 bias, 2 shift left 1, 3 shift left 1 and bias, 4 shift
   left 2, 6 shift right 1), then clamped to [-1, 1]; 5 and 7 have no meaning and are the identity *(unverified)*"
  (let ((y (case m
             (1 (fsub :f32 :rne x (fconst :f32 0.5)))
             (2 (fmul :f32 :rne x (fconst :f32 2.0)))
             (3 (fmul :f32 :rne (fsub :f32 :rne x (fconst :f32 0.5)) (fconst :f32 2.0)))
             (4 (fmul :f32 :rne x (fconst :f32 4.0)))
             (6 (fdiv :f32 :rne x (fconst :f32 2.0)))
             (otherwise x))))
    (fclamp y (fconst :f32 -1.0) (fconst :f32 1.0))))

;;; ---- one input, one portion ----------------------------------------------------------------------

(defun rc-input (sh byte alpha)
  "the input BYTE as a vec4: RGB portion (ALPHA 0) the register's rgb or aaa, alpha portion its b or a in
   every lane; then mapped"
  (declare (type shade sh) (type u8 byte) (type (unsigned-byte 1) alpha))
  (let* ((r (shade-temp sh (logand byte 15))) (ch (ldb (byte 1 4) byte))
         (v (if (= alpha 0)
                (if (= ch 1) (vec4-splat (vec4-ref r 3)) r)
                (vec4-splat (vec4-ref r (if (= ch 1) 3 2))))))
    (fmap (x) (rc-map-lane x (ldb (byte 3 5) byte)) v)))

(defun rc-dot3 (a b)
  (declare (type vec4 a b))
  (vec4-splat (vec4-dot 3 a b)))

(defun rc-portion (sh in out alpha mux-bit)
  "a portion: -> AB, CD and SUM (mapped and clamped) as three vec4s in the shading machine's condition
   registers 0, 1, and its address bank 0"
  (declare (type shade sh) (type u32 in out) (type (unsigned-byte 1) alpha mux-bit))
  (let* ((a (rc-input sh (ldb (byte 8 24) in) alpha)) (b (rc-input sh (ldb (byte 8 16) in) alpha))
         (c (rc-input sh (ldb (byte 8 8) in) alpha)) (d (rc-input sh (ldb (byte 8 0) in) alpha))
         (flags (ash out -12)) (m (ldb (byte 3 3) flags))
         (ab (if (and (= alpha 0) (= (ldb (byte 1 1) flags) 1)) (rc-dot3 a b)
                 (fmap (x y) (fmul :f32 :rne x y) a b)))
         (cd (if (and (= alpha 0) (= (ldb (byte 1 0) flags) 1)) (rc-dot3 c d)
                 (fmap (x y) (fmul :f32 :rne x y) c d)))
         (sum (if (= (ldb (byte 1 2) flags) 0)
                  (fmap (x y) (fadd :f32 :rne x y) ab cd)
                  (if (= mux-bit 1) cd ab))))
    (shade-set-cc sh 0 (fmap (x) (rc-out-lane x m) ab))
    (shade-set-cc sh 1 (fmap (x) (rc-out-lane x m) cd))
    (shade-set-addr sh 0 (fmap (x) (rc-out-lane x m) sum)))
  nil)

(defun rc-write (sh reg v mask)
  "register REG (0 discards) := V in MASK"
  (declare (type shade sh) (type (unsigned-byte 4) reg mask) (type vec4 v))
  (unless (= reg 0)
    (shade-set-temp sh reg (vec4-merge (shade-temp sh reg) v mask)))
  nil)

(defun rc-mux-bit (sh msb)
  "the mux's select: r0.a >= 0.5 (MSB), else the low bit of r0.a * 255 as an integer"
  (declare (type shade sh) (type (unsigned-byte 1) msb))
  (let ((a (vec4-ref (shade-temp sh 12) 3)))
    (if (= msb 1)
        (fle :f32 (fconst :f32 0.5) a)
        (logand (wrap 32 (fcvt-to-int :f32 :rtz (fmul :f32 :rne a (fconst :f32 255.0)) 0 4294967295)) 1))))

(defun rc-argb (c)
  "an ARGB8888 factor as a vec4 of floats (r g b a)"
  (declare (type u32 c))
  (vec4-bits (fdiv :f32 :rne (int-to-f :f32 :rne (ldb (byte 8 16) c)) (fconst :f32 255.0))
             (fdiv :f32 :rne (int-to-f :f32 :rne (ldb (byte 8 8) c)) (fconst :f32 255.0))
             (fdiv :f32 :rne (int-to-f :f32 :rne (ldb (byte 8 0) c)) (fconst :f32 255.0))
             (fdiv :f32 :rne (int-to-f :f32 :rne (ldb (byte 8 24) c)) (fconst :f32 255.0))))

;;; ---- the combiners -------------------------------------------------------------------------------

(defun nv2a-combine (nv2a sh)
  "the colour the combiners of NV2A's RC-STAGE and RC-FINAL state make from the registers SH holds
   (temporaries 3 fog, 4 v0, 5 v1, 8-11 t0-t3) -> the RGBA vec4; 0 and a refusal without a final combiner"
  (declare (type nv2a nv2a) (type shade sh))
  (let* ((gfx (nv2a-gfx nv2a))
         (n (gs rc-stage count)) (flags (gs rc-final flags))
         (mux-msb (ldb (byte 1 0) flags)) (u0 (ldb (byte 1 4) flags)) (u1 (ldb (byte 1 8) flags)))
    (shade-set-temp sh 0 0)
    (shade-set-temp sh 13 0)
    (shade-set-temp sh 12 (vec4-bits 0 0 0 (if (= (logand (gs rc-final stage-program) #x1F) 0)
                                                (fconst :f32 1.0)
                                                (vec4-ref (shade-temp sh 8) 3))))
    (dotimes (i n)
      (shade-set-temp sh 1 (rc-argb (gs rc-stage (if (= u0 1) i 0) factor0)))
      (shade-set-temp sh 2 (rc-argb (gs rc-stage (if (= u1 1) i 0) factor1)))
      (let ((mux (rc-mux-bit sh mux-msb)) (cout (gs rc-stage i color-out)) (aout (gs rc-stage i alpha-out)))
        (rc-portion sh (gs rc-stage i color-in) cout 0 mux)
        (let ((cab (shade-cc sh 0)) (ccd (shade-cc sh 1)) (csum (shade-addr sh 0)))
          (rc-portion sh (gs rc-stage i alpha-in) aout 1 mux)
          (let ((aab (shade-cc sh 0)) (acd (shade-cc sh 1)) (asum (shade-addr sh 0)))
            (rc-write sh (ldb (byte 4 4) cout) cab 7)
            (when (= (ldb (byte 1 19) cout) 1)
              (rc-write sh (ldb (byte 4 4) cout) (vec4-splat (vec4-ref cab 2)) 8))
            (rc-write sh (ldb (byte 4 0) cout) ccd 7)
            (when (= (ldb (byte 1 18) cout) 1)
              (rc-write sh (ldb (byte 4 0) cout) (vec4-splat (vec4-ref ccd 2)) 8))
            (rc-write sh (ldb (byte 4 8) cout) csum 7)
            (rc-write sh (ldb (byte 4 4) aout) aab 8)
            (rc-write sh (ldb (byte 4 0) aout) acd 8)
            (rc-write sh (ldb (byte 4 8) aout) asum 8)))))
    (if (= (gs rc-final enable) 0)
        (progn
          (nv2a-refuse-block nv2a 29 "a pixel without a final combiner (its colour)")
          0)
        (let* ((in0 (gs rc-final in0)) (in1 (gs rc-final in1)) (fl (logand in1 #xFF)))
          (shade-set-temp sh 1 (rc-argb (gs rc-final factor0)))
          (shade-set-temp sh 2 (rc-argb (gs rc-final factor1)))
          (let* ((e (rc-input sh (ldb (byte 8 24) in1) 0)) (f (rc-input sh (ldb (byte 8 16) in1) 0))
                 (v1 (shade-temp sh 5)) (r0 (shade-temp sh 12))
                 (s (fmap (x y)
                          (let ((z (fadd :f32 :rne (if (= (ldb (byte 1 6) fl) 1) (fsub :f32 :rne (fconst :f32 1.0) x) x)
                                         (if (= (ldb (byte 1 5) fl) 1) (fsub :f32 :rne (fconst :f32 1.0) y) y))))
                            (if (= (ldb (byte 1 7) fl) 1) (fsat z) z))
                          v1 r0)))
            (shade-set-temp sh 14 (vec4-merge s 0 7))
            (shade-set-temp sh 15 (vec4-merge (fmap (x y) (fmul :f32 :rne x y) e f) 0 7))
            (let ((a (rc-input sh (ldb (byte 8 24) in0) 0)) (b (rc-input sh (ldb (byte 8 16) in0) 0))
                  (c (rc-input sh (ldb (byte 8 8) in0) 0)) (d (rc-input sh (ldb (byte 8 0) in0) 0))
                  (g (rc-input sh (ldb (byte 8 8) in1) 1)))
              (vec4-merge (fmap (a b c d) (fadd :f32 :rne d (fadd :f32 :rne (fmul :f32 :rne c (fsub :f32 :rne (fconst :f32 1.0) a))
                                                                      (fmul :f32 :rne b a)))
                                a b c d)
                          g 8)))))))
