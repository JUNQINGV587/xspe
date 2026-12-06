;;;; frag.lisp - the PICA200's fragment pipeline: the TEV stages, fog, the tests, blending and logic ops.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What the fixed-function fragment units compute on a fragment's 8-bit
;;;; channels [SCARLETNX] (raster.c, its port of Azahar's sw_texturing.cpp
;;;; and sw_framebuffer.cpp) [AZAHAR]. Each equation is declared once, as an
;;;; integer expression of its inputs, and the functions are made from it:
;;;; the reference rasterizer (raster.lisp) runs them, and the PICA host's
;;;; matcher (src/isel/pica.lisp) proves a guest's combination equal to them
;;;; by the same expressions.
;;;;
;;;;   *PICA-TEV-OP-EXPR*     one channel of a TEV stage's operation OP on the
;;;;                          operands A B C (0-255): replace, modulate, add,
;;;;                          add-signed, interpolate, subtract, multiply-add,
;;;;                          add-multiply (dot3, 6 and 7, reads the three
;;;;                          channels: PICA-TEV-DOT3)
;;;;   *PICA-TEV-SCALE-EXPR*  the result R times SCALE (1, 2, 4), clamped
;;;;   *PICA-BLEND-EXPR*      one channel of the blend: the equation EQ (add,
;;;;                          subtract, reverse subtract, min, max) on the
;;;;                          source S and destination D times their factors
;;;;                          SF and DF, divided by 255, clamped
;;;;   *PICA-BLEND-FACTOR-EXPR* a factor's value from its 4-bit code
;;;;
;;;; The operand modifiers, the sources (gfx.lisp's ENV-SOURCE numbering is
;;;; the register's), the buffer, the comparisons, the stencil actions and the
;;;; logic ops are functions here.

(in-package :isa.pica)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *pica-tev-op-expr*
    '(if (= op 0) a
         (if (= op 1) (floor (* a b) 255)
             (if (= op 2) (min (+ a b) 255)
                 (if (= op 3) (min (max (- (+ a b) 128) 0) 255)
                     (if (= op 4) (floor (+ (* a c) (* b (- 255 c))) 255)
                         (if (= op 5) (max (- a b) 0)
                             (if (= op 8) (min (floor (+ (* a b) (* 255 c)) 255) 255)
                                 (if (= op 9) (floor (* (min (+ a b) 255) c) 255)
                                     0))))))))
    "one channel of a TEV operation OP (0-15) on the operands A B C, 0-255 [SCARLETNX] (raster.c color_combine,
     alpha_combine); the dot products 6 and 7 are not channel-wise (PICA-TEV-DOT3), the codes 10-15 give 0")
  (defparameter *pica-tev-scale-expr* '(min (* r scale) 255)
    "a stage's result R scaled by SCALE (1, 2 or 4) and clamped [SCARLETNX] (raster.c tev)")
  (defparameter *pica-blend-expr*
    '(min (max (if (= eq 0) (floor (+ (* s sf) (* d df)) 255)
                   (if (= eq 1) (truncate (- (* s sf) (* d df)) 255)
                       (if (= eq 2) (truncate (- (* d df) (* s sf)) 255)
                           (if (= eq 3) (floor (min (* s sf) (* d df)) 255)
                               (if (= eq 4) (floor (max (* s sf) (* d df)) 255) 0)))))
               0)
          255)
    "one channel of the blend: equation EQ (0 add, 1 subtract, 2 reverse subtract, 3 min, 4 max, others 0) of
     the source S times its factor SF and the destination D times DF, all 0-255, divided by 255 toward zero,
     clamped [SCARLETNX] (raster.c blend_equation, pixel_color)")
  (defparameter *pica-blend-factor-expr*
    '(if (= f 0) 0
         (if (= f 1) 255
             (if (= f 2) s
                 (if (= f 3) (- 255 s)
                     (if (= f 4) d
                         (if (= f 5) (- 255 d)
                             (if (= f 6) sa
                                 (if (= f 7) (- 255 sa)
                                     (if (= f 8) da
                                         (if (= f 9) (- 255 da)
                                             (if (= f 10) kc
                                                 (if (= f 11) (- 255 kc)
                                                     (if (= f 12) ka
                                                         (if (= f 13) (- 255 ka)
                                                             (if (= f 14) (if (= alpha 1) 255 (min sa (- 255 da)))
                                                                 s)))))))))))))))
    "a blend factor F (4 bits) of one channel: S and D the channel's source and destination, SA and DA their
     alphas, KC the constant's channel, KA its alpha, ALPHA 1 on the alpha channel; 14 source alpha
     saturate; an unknown code the source [SCARLETNX] (raster.c blend_factor)"))

(defun pica-blend-form (eq sf df s d sa da kc ka alpha)
  "the blend of one channel as an expression of the forms S D SA DA KC KA (the channel's source and
   destination, their alphas, the constant's channel and alpha), the equation EQ and factors SF DF (integers),
   ALPHA 1 on the alpha channel: *PICA-BLEND-EXPR* with *PICA-BLEND-FACTOR-EXPR*'s factors; the matcher
   (src/isel/pica.lisp, PICA-BLEND-MATCH) proves a guest's blend equal to it"
  `(let* ((s ,s) (d ,d) (sa ,sa) (da ,da) (kc ,kc) (ka ,ka) (alpha ,alpha)
          (sf (let ((f ,sf)) ,*pica-blend-factor-expr*))
          (df (let ((f ,df)) ,*pica-blend-factor-expr*))
          (eq ,eq))
     ,*pica-blend-expr*))

(defmacro define-pica-frag-fns ()
  `(progn
     (defun pica-tev-op (op a b c)
       "one channel of TEV operation OP: *PICA-TEV-OP-EXPR*"
       (declare (type u32 op a b c))
       (let ((v ,*pica-tev-op-expr*)) (declare (type s32 v)) (ldb (byte 8 0) v)))
     (defun pica-tev-scale (r scale)
       "*PICA-TEV-SCALE-EXPR*"
       (declare (type u32 r scale))
       ,*pica-tev-scale-expr*)
     (defun pica-blend-channel (eq s d sf df)
       "*PICA-BLEND-EXPR*"
       (declare (type u32 eq s d sf df))
       (let ((v ,*pica-blend-expr*)) (declare (type s32 v)) v))
     (defun pica-blend-factor-channel (f s d sa da kc ka alpha)
       "*PICA-BLEND-FACTOR-EXPR*"
       (declare (type u32 f s d sa da kc ka alpha))
       (let ((v ,*pica-blend-factor-expr*)) (declare (type s32 v)) v))))
(define-pica-frag-fns)

(defun pica-tev-scale-of (field)
  "a scale field (2 bits): 1, 2, 4; 3 is 1"
  (declare (type u32 field))
  (case (ldb (byte 2 0) field) (1 2) (2 4) (otherwise 1)))

(defmacro pica-chan (c k) `(ldb (byte 8 (* 8 ,k)) ,c))

(defun pica-color-mod (m c k)
  "channel K (0-2) of colour modifier M (4 bits) on the source colour C (#xAABBGGRR); the unassigned ones 0
   [SCARLETNX] (raster.c color_modifier)"
  (declare (type u32 m c k))
  (case m
    (0 (pica-chan c k)) (1 (- 255 (pica-chan c k)))
    (2 (pica-chan c 3)) (3 (- 255 (pica-chan c 3)))
    (4 (pica-chan c 0)) (5 (- 255 (pica-chan c 0)))
    (8 (pica-chan c 1)) (9 (- 255 (pica-chan c 1)))
    (12 (pica-chan c 2)) (13 (- 255 (pica-chan c 2)))
    (otherwise 0)))

(defun pica-alpha-mod (m c)
  "alpha modifier M (3 bits) on the source colour C: alpha, red, green, blue, each also as 255 less it
   [SCARLETNX] (raster.c alpha_modifier)"
  (declare (type u32 m c))
  (let ((x (case (ldb (byte 2 1) m) (0 (pica-chan c 3)) (1 (pica-chan c 0)) (2 (pica-chan c 1)) (otherwise (pica-chan c 2)))))
    (declare (type u32 x))
    (if (logbitp 0 m) (- 255 x) x)))

(defmacro pica-dot3-form (a0 a1 a2 b0 b1 b2)
  (flet ((term (a b) `(truncate (+ (* (- (* 2 ,a) 255) (- (* 2 ,b) 255)) 128) 256)))
    `(let ((d (+ ,(term a0 b0) ,(term a1 b1) ,(term a2 b2))))
       (declare (type s32 d))
       (min (max d 0) 255))))

(defun pica-tev-dot3 (a0 a1 a2 b0 b1 b2)
  "the dot product of operations 6 and 7: sum of ((2a - 255)(2b - 255) + 128) / 256 over the three channels,
   clamped [SCARLETNX] (raster.c color_combine)"
  (declare (type u32 a0 a1 a2 b0 b1 b2))
  (pica-dot3-form a0 a1 a2 b0 b1 b2))

(declaim (type (simple-array u32 (8)) *pica-tev-sources*))
(defvar *pica-tev-sources* (make-array 8 :element-type 'u32 :initial-element 0)
  "the stage's source colours: 0 primary, 1 fragment primary, 2 fragment secondary, 3-6 textures 0-3")

(defun pica-tev-source (s buffer constant previous)
  "the colour of TEV source S (4 bits): *PICA-TEV-SOURCES* 0-6, 13 the buffer, 14 the constant, 15 the
   previous stage's result; the others zero"
  (declare (type u32 s buffer constant previous))
  (cond ((< s 7) (aref *pica-tev-sources* s))
        ((= s 13) buffer) ((= s 14) constant) ((= s 15) previous)
        (t 0)))

(defun pica-tev (g)
  "the six TEV stages of G's registers on *PICA-TEV-SOURCES* -> the combined colour #xAABBGGRR; stage 0's
   previous in colour sources 0 and 1 reads source 2 instead; stages 0-3 may write the combiner buffer, which
   the next stage reads [SCARLETNX] (raster.c tev)"
  (declare (type pica-gpu g))
  (let ((out 0) (buffer 0) (next (pg-reg g +r-tev-buffer-color+)) (config (pg-reg g +r-fog-mode+)))
    (declare (type u32 out buffer next config))
    (dotimes (s 6)
      (let* ((at (case s (0 #x0c0) (1 #x0c8) (2 #x0d0) (3 #x0d8) (4 #x0f0) (otherwise #x0f8)))
             (src (pg-reg g at)) (mods (pg-reg g (+ at 1))) (ops (pg-reg g (+ at 2)))
             (constant (pg-reg g (+ at 3))) (scales (pg-reg g (+ at 4)))
             (previous out)
             (cs0 (ldb (byte 4 0) src)) (cs1 (ldb (byte 4 4) src)) (cs2 (ldb (byte 4 8) src))
             (cop (ldb (byte 4 0) ops)) (aop (ldb (byte 4 16) ops))
             (rgb 0) (alpha 0))
        (declare (type u32 at src mods ops constant scales previous cs0 cs1 cs2 cop aop rgb alpha))
        (when (= s 0)
          (when (= cs0 15) (setq cs0 cs2))
          (when (= cs1 15) (setq cs1 cs2)))
        (let ((c0 (pica-tev-source cs0 buffer constant previous))
              (c1 (pica-tev-source cs1 buffer constant previous))
              (c2 (pica-tev-source cs2 buffer constant previous))
              (m0 (ldb (byte 4 0) mods)) (m1 (ldb (byte 4 4) mods)) (m2 (ldb (byte 4 8) mods)))
          (declare (type u32 c0 c1 c2 m0 m1 m2))
          (if (or (= cop 6) (= cop 7))
              (let ((d (pica-tev-dot3 (pica-color-mod m0 c0 0) (pica-color-mod m0 c0 1) (pica-color-mod m0 c0 2)
                                      (pica-color-mod m1 c1 0) (pica-color-mod m1 c1 1) (pica-color-mod m1 c1 2))))
                (declare (type u32 d))
                (setq rgb (logior d (ash d 8) (ash d 16)))
                (when (= cop 7) (setq alpha d)))
              (dotimes (k 3)
                (setq rgb (logior rgb (ash (pica-tev-op cop (pica-color-mod m0 c0 k) (pica-color-mod m1 c1 k)
                                                        (pica-color-mod m2 c2 k))
                                           (* 8 k))))))
          (unless (= cop 7)
            (setq alpha (pica-tev-op aop
                                     (pica-alpha-mod (ldb (byte 3 12) mods) (pica-tev-source (ldb (byte 4 16) src) buffer constant previous))
                                     (pica-alpha-mod (ldb (byte 3 16) mods) (pica-tev-source (ldb (byte 4 20) src) buffer constant previous))
                                     (pica-alpha-mod (ldb (byte 3 20) mods) (pica-tev-source (ldb (byte 4 24) src) buffer constant previous))))))
        (let ((cm (pica-tev-scale-of (ldb (byte 2 0) scales))) (am (pica-tev-scale-of (ldb (byte 2 16) scales))))
          (declare (type u32 cm am))
          (setq out (logior (pica-tev-scale (pica-chan rgb 0) cm) (ash (pica-tev-scale (pica-chan rgb 1) cm) 8)
                            (ash (pica-tev-scale (pica-chan rgb 2) cm) 16) (ash (pica-tev-scale alpha am) 24))))
        (setq buffer next)
        (when (and (< s 4) (logbitp (+ 8 s) config)) (setq next (logior (logand next #xFF000000) (logand out #xFFFFFF))))
        (when (and (< s 4) (logbitp (+ 12 s) config)) (setq next (logior (logand next #xFFFFFF) (logand out #xFF000000))))))
    out))

(defun pica-compare-op (f a b)
  "comparison F (3 bits: never, always, ==, !=, <, <=, >, >=) of A and B -> 1 when it holds"
  (declare (type u32 f a b))
  (case (ldb (byte 3 0) f)
    (0 0) (1 1) (2 (if (= a b) 1 0)) (3 (if (/= a b) 1 0)) (4 (if (< a b) 1 0)) (5 (if (<= a b) 1 0))
    (6 (if (> a b) 1 0)) (otherwise (if (>= a b) 1 0))))

(defun pica-stencil-action (action old ref)
  "stencil action ACTION (3 bits) on the value OLD with the reference REF [SCARLETNX] (raster.c stencil_action)"
  (declare (type u32 action old ref))
  (case (ldb (byte 3 0) action)
    (0 old) (1 0) (2 ref) (3 (+ (min old 254) 1)) (4 (- (max old 1) 1)) (5 (logxor old #xFF))
    (6 (ldb (byte 8 0) (+ old 1))) (otherwise (ldb (byte 8 0) (- (+ old 256) 1)))))

(defun pica-logic (s d op)
  "logic op OP (4 bits) on the bytes S and D [SCARLETNX] (raster.c logic_op)"
  (declare (type u32 s d op))
  (ldb (byte 8 0)
       (case (ldb (byte 4 0) op)
         (0 0) (1 (logand s d)) (2 (logand s (lognot d))) (3 s) (4 255) (5 (lognot s)) (6 d) (7 (lognot d))
         (8 (lognot (logand s d))) (9 (logior s d)) (10 (lognot (logior s d))) (11 (logxor s d))
         (12 (lognot (logxor s d))) (13 (logand (lognot s) d)) (14 (logior s (lognot d))) (otherwise (logior (lognot s) d)))))

(defun pica-blend-factor-value (k f src dst constant)
  "channel K's blend factor F (4 bits) for the colours SRC, DST and CONSTANT (#xAABBGGRR):
   *PICA-BLEND-FACTOR-EXPR* on the channel's values"
  (declare (type u32 k f src dst constant))
  (pica-blend-factor-channel f (pica-chan src k) (pica-chan dst k) (pica-chan src 3) (pica-chan dst 3)
                             (pica-chan constant k) (pica-chan constant 3) (if (= k 3) 1 0)))

(defun pica-blend (g src dst)
  "OM_BLEND's blend of SRC over DST (#xAABBGGRR) [SCARLETNX] (raster.c pixel_color)"
  (declare (type pica-gpu g) (type u32 src dst))
  (let ((p (pg-reg g +r-om-blend+)) (constant (pg-reg g +r-om-blend-const+)) (out 0))
    (declare (type u32 p constant out))
    (dotimes (k 4)
      (let ((sf (pica-blend-factor-value k (if (< k 3) (ldb (byte 4 16) p) (ldb (byte 4 24) p)) src dst constant))
            (df (pica-blend-factor-value k (if (< k 3) (ldb (byte 4 20) p) (ldb (byte 4 28) p)) src dst constant))
            (eq (if (< k 3) (ldb (byte 3 0) p) (ldb (byte 3 8) p))))
        (declare (type u32 sf df eq))
        (setq out (logior out (ash (pica-blend-channel eq (pica-chan src k) (pica-chan dst k) sf df) (* 8 k))))))
    out))

(defun pica-fog-apply (g depth c)
  "FOG_MODE 5's fog on the colour C at DEPTH (0-1): the LUT's factor k of the depth times 128 (1 - depth with
   bit 16), Cout = k C + (1 - k) FOG_COLOR [SCARLETNX] (raster.c fog)"
  (declare (type pica-gpu g) (type single-float depth) (type u32 c))
  (if (/= (ldb (byte 3 0) (pg-reg g +r-fog-mode+)) 5)
      c
      (let* ((index (if (logbitp 16 (pg-reg g +r-fog-mode+)) (* (- 1.0 depth) 128.0) (* depth 128.0)))
             (i (min (max (bits-f32 (fround-int :f32 :rdn (f32-bits index))) 0.0) 127.0))
             (f (- index i)) (e (aref (pg-lut-fog g) (truncate i)))
             (diff (float (sext 13 (ldb (byte 13 0) e)) 1.0))
             (k (min (max (+ (/ (float (ldb (byte 11 13) e) 1.0) 2047.0) (* (/ diff 2047.0) f)) 0.0) 1.0))
             (fc (pg-reg g +r-fog-color+)) (out (logand c #xFF000000)))
        (declare (type single-float index i f diff k) (type u32 e fc out))
        (dotimes (ch 3)
          (setq out (logior out (ash (ldb (byte 8 0) (truncate (+ (* k (float (pica-chan c ch) 1.0))
                                                                  (* (- 1.0 k) (float (pica-chan fc ch) 1.0)))))
                                     (* 8 ch)))))
        out)))
