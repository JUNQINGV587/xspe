;;;; proctex.lisp - the PICA200's procedural texture (unit 3): one texel from a fragment's coordinates, as Azahar computes it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The description the presenter's shader follows (src/present/envshade.lisp)
;;;; and its test compares with: PICA-PROCTEX of the derived state (the gfx
;;;; group PROCTEX, derive.lisp) and the tables (PG-LUT-PROCTEX: noise 0-127,
;;;; colour map 128-255, alpha map 256-383, colours 384-639, colour
;;;; differences 640-895). Azahar's software rasterizer's ProcTex
;;;; (video_core/renderer_software/sw_proctex.cpp) [AZAHAR], from memory
;;;; *(unverified)*:
;;;;
;;;;   u, v       |s|, |t| of texture coordinate COORDINATE
;;;;   shift      before the noise: u's offset from v and v's from u, by
;;;;              the shift mode (odd: rows 2-3 of every 4, even: rows 1-2),
;;;;              0.5, or 1 under a mirrored repeat
;;;;   noise      9 * frequency * |coordinate + phase| per axis; four
;;;;              gradients of a hash of the integer corners (NoiseRand2D),
;;;;              weighted by the noise table at the fractions; u and v move
;;;;              by noise * amplitude / 4095, made positive again
;;;;   clamp      to zero (past 1), to the edge, repeat, mirrored repeat,
;;;;              pulse (0 up to 0.5, else 1)
;;;;   combine    one value from u and v (gfx.lisp's list), through the map
;;;;              table: a table of 128 entries is read at x * 128, each
;;;;              entry a 12-bit value and a signed 12-bit difference to the
;;;;              next, both / 4095
;;;;   colour     the colour table at OFFSET + value * (WIDTH - 1): nearest
;;;;              (rounded) or linear (the entry plus the fraction times the
;;;;              difference table's entry, whose signed bytes are half the
;;;;              difference)
;;;;   alpha      with SEPARATE-ALPHA: the alpha combiner's value through the
;;;;              alpha map, times 255

(in-package :isa.pica)

(defun pt-lookup (lut base x)
  "the value table at BASE (128 entries; each a 12-bit value and a signed 12-bit difference to the next, both
   / 4095) at X in [0, 1]: x = 1 is the last entry plus its difference"
  (declare (type (simple-array u32 (896)) lut) (type u32 base) (type single-float x))
  (let* ((c (* (max x 0.0) 128.0)) (i (min (truncate c) 127)) (frac (- c (float i 1.0))) (w (aref lut (+ base i))))
    (declare (type single-float c frac) (type u32 i w))
    (/ (+ (float (ldb (byte 12 0) w) 1.0) (* frac (float (sext 12 (ldb (byte 12 12) w)) 1.0))) 4095.0)))

(defun pt-rand1 (v)
  (declare (type u32 v))
  (logxor (logand (* (+ (mod v 9) 2) 3) #xF)
          (case (logand (floor v 9) #xF)
            (0 0) (1 4) (2 10) (3 8) (4 4) (5 9) (6 7) (7 12) (8 5) (9 15) (10 13) (11 14) (12 11) (13 15)
            (14 2) (otherwise 11))))

(defun pt-rand2 (x y)
  "NoiseRand2D: a gradient in [-1, 1] for the integer corner (X, Y)"
  (declare (type u32 x y))
  (let* ((u2 (pt-rand1 x)) (v2 (pt-rand1 y)))
    (declare (type u32 u2 v2))
    (when (= (logand u2 3) 1) (setq v2 (+ v2 4)))
    (setq v2 (logxor v2 (* (logand u2 1) 6)))
    (setq v2 (logand (+ v2 10 u2) #xF))
    (setq v2 (logxor v2 (case u2
                          (0 10) (1 2) (2 15) (3 8) (4 0) (5 7) (6 4) (7 5) (8 5) (9 13) (10 2) (11 6) (12 13)
                          (13 9) (14 3) (otherwise 14))))
    (+ -1.0 (/ (* (float v2 1.0) 2.0) 15.0))))

(defun pt-noise (g lut u v)
  "the noise at (U, V): NoiseCoef"
  (declare (type gfx g) (type (simple-array u32 (896)) lut) (type single-float u v))
  (let* ((x (* 9.0 (gfx-ref g proctex u-frequency) (abs (+ u (gfx-ref g proctex u-phase)))))
         (y (* 9.0 (gfx-ref g proctex v-frequency) (abs (+ v (gfx-ref g proctex v-phase)))))
         (xi (truncate x)) (yi (truncate y))
         (xf (- x (float xi 1.0))) (yf (- y (float yi 1.0)))
         (g0 (* (pt-rand2 xi yi) (+ xf yf)))
         (g1 (* (pt-rand2 (+ xi 1) yi) (+ xf yf -1.0)))
         (g2 (* (pt-rand2 xi (+ yi 1)) (+ xf yf -1.0)))
         (g3 (* (pt-rand2 (+ xi 1) (+ yi 1)) (+ xf yf -2.0)))
         (xn (pt-lookup lut 0 xf)) (yn (pt-lookup lut 0 yf)))
    (declare (type single-float x y xf yf g0 g1 g2 g3 xn yn) (type u32 xi yi))
    (+ (* (+ (* g0 (- 1.0 xn)) (* g1 xn)) (- 1.0 yn)) (* (+ (* g2 (- 1.0 xn)) (* g3 xn)) yn))))

(defun pt-shift (x mode clamp)
  "the shift offset (GetShiftOffset) from the other coordinate X"
  (declare (type single-float x) (type u32 mode clamp))
  (let ((offset (if (= clamp 3) 1.0 0.5)) (i (truncate x)))
    (declare (type single-float offset) (type u32 i))
    (case mode
      (1 (* offset (float (mod (floor i 2) 2) 1.0)))
      (2 (* offset (float (mod (floor (+ i 1) 2) 2) 1.0)))
      (otherwise 0.0))))

(defun pt-clamp (x mode)
  (declare (type single-float x) (type u32 mode))
  (case mode
    (0 (if (> x 1.0) 0.0 x))
    (1 (min x 1.0))
    (2 (- x (float (floor x) 1.0)))
    (3 (let ((i (truncate x))) (declare (type u32 i))
         (if (= (mod i 2) 0) (- x (float i 1.0)) (- 1.0 (- x (float i 1.0))))))
    (4 (if (<= x 0.5) 0.0 1.0))
    (otherwise x)))

(defun pt-combine (u v combiner)
  (declare (type single-float u v) (type u32 combiner))
  (case combiner
    (0 u)
    (1 (* u u))
    (2 v)
    (3 (* v v))
    (4 (* (+ u v) 0.5))
    (5 (* (+ (* u u) (* v v)) 0.5))
    (6 (min (sqrt (+ (* u u) (* v v))) 1.0))
    (7 (min u v))
    (8 (max u v))
    (otherwise (min (* (+ (* (+ u v) 0.5) (sqrt (+ (* u u) (* v v)))) 0.5) 1.0))))

(defun pica-proctex (g lut s tt)
  "the procedural texture's texel at texture coordinates (S, TT) under G's PROCTEX and the tables LUT -> RGBA8
   (#xAABBGGRR)"
  (declare (type gfx g) (type (simple-array u32 (896)) lut) (type single-float s tt))
  (let* ((u (abs s)) (v (abs tt))
         (uc (gfx-ref g proctex u-clamp)) (vc (gfx-ref g proctex v-clamp))
         (ushift (pt-shift v (gfx-ref g proctex u-shift) uc))
         (vshift (pt-shift u (gfx-ref g proctex v-shift) vc)))
    (declare (type single-float u v ushift vshift) (type u32 uc vc))
    (when (= (gfx-ref g proctex noise) 1)
      (let ((n (pt-noise g lut u v)))
        (declare (type single-float n))
        (setq u (abs (+ u (/ (* n (gfx-ref g proctex u-amplitude)) 4095.0)))
              v (abs (+ v (/ (* n (gfx-ref g proctex v-amplitude)) 4095.0))))))
    (setq u (pt-clamp (+ u ushift) uc) v (pt-clamp (+ v vshift) vc))
    (let* ((value (pt-lookup lut 128 (pt-combine u v (gfx-ref g proctex color-combiner))))
           (index (+ (float (gfx-ref g proctex offset) 1.0)
                     (* value (float (- (max (gfx-ref g proctex width) 1) 1) 1.0))))
           (rgba 0))
      (declare (type single-float value index) (type u32 rgba))
      (if (= (gfx-ref g proctex filter) 1)
          (let* ((i (min (truncate (max index 0.0)) 255)) (frac (- index (float i 1.0)))
                 (c (aref lut (+ 384 i))) (d (aref lut (+ 640 i))))
            (declare (type u32 i c d) (type single-float frac))
            (dotimes (k 4)
              (let ((x (+ (float (ldb (byte 8 (* 8 k)) c) 1.0)
                          (* frac (float (* 2 (sext 8 (ldb (byte 8 (* 8 k)) d))) 1.0)))))
                (declare (type single-float x))
                (setq rgba (logior rgba (ash (logand (truncate (max x 0.0)) #xFF) (* 8 k)))))))
          (setq rgba (aref lut (+ 384 (min 255 (truncate (+ (max index 0.0) 0.5)))))))
      (when (= (gfx-ref g proctex separate-alpha) 1)
        (let ((a (pt-lookup lut 256 (pt-combine u v (gfx-ref g proctex alpha-combiner)))))
          (declare (type single-float a))
          (setq rgba (logior (logand rgba #xFFFFFF) (ash (logand (truncate (* (max a 0.0) 255.0)) #xFF) 24)))))
      rgba)))
