;;;; rdpvd.lisp - the N64 RDP's pair with the Voodoo2: its drawing commands as Voodoo writes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RDP (src/isa/rdp) runs every command; its three drawing commands (triangles, texture
;;;; rectangles, fill rectangles) come here instead of its rasteriser (RV-INSTALL), with the
;;;; primitive's context (PX-INIT) set and the command's edges decoded by the RDP's own
;;;; TRIANGLE-SETUP and TEX-RECT-SETUP. For each:
;;;;
;;;;   image    the colour image (16-bit RGBA) in the Voodoo's back buffer, the Z image in its
;;;;            auxiliary buffer: loaded from RDRAM by LFB writes over the box the primitive
;;;;            may reach, written back by LFB reads (RV-FLUSH) before a TMEM load, at a new
;;;;            image and at Sync Full; then the copy is dropped (*RV-RELOAD* :list), so what
;;;;            the CPU writes between lists is seen
;;;;   geometry the edges (H, M, L) as up to four Voodoo triangles: the two trapezoids
;;;;            YH..YM and YM..YL, each cut along a diagonal; every vertex moved by half a
;;;;            pixel, so that the Voodoo's centre test is the RDP's test of a pixel's top-left
;;;;            sample ([AETHER64]'s coverage with antialiasing off)
;;;;   planes   each attribute a plane over the pixel's corner, from the value at the major
;;;;            edge's first row and d/dx, d/de: start at vertex A's pixel and d/dx, d/dy as
;;;;            the Voodoo iterates them ([SST1] 5.4 - 5.14); S and T with the tile's shift
;;;;            and its SL, TL in them, over W when perspective
;;;;   colour   the combiner's two cycles as one channel's expression of the inputs of
;;;;            src/isel/vd.lisp (*VD2-INPUTS*), matched onto the colour and alpha units by
;;;;            VD2-MATCH with the primitive and environment colours placed in color0 and
;;;;            color1; failing an exact one, the shade-free part baked on the CPU (into the
;;;;            texture or a constant), as [OPTN64] core/dos/vd_kernel.s does
;;;;   blend    the blender's equation searched over alphaMode's factors and the fog unit
;;;;            (RV-BLEND-PLAN): the least error on samples
;;;;   texture  the tile's texels read by the RDP's own FETCH-POINT for one wrap period (two
;;;;            for a mirror) or the clamp range, in a power-of-two Voodoo texture, its format
;;;;            the one whose decode (VD-TEXEL-DECODE) gives every texel back; cached
;;;;
;;;; What the Voodoo cannot draw goes to the RDP's own rasteriser (in RDRAM, the Voodoo's copy
;;;; written back first), each time counted with its reason (RV-COUNT, *RV-COUNTS*). Each
;;;; approximation is counted with its name too. The pair runs where it plans (the evaluator,
;;;; as src/isel/psxgpuvd.lisp); its tests compare it with the RDP's rasteriser through the
;;;; reference Voodoo (tests/isel/rdpvd.lisp).

(in-package :isa.voodoo)

(defvar *rv-vd* nil "the Voodoo")
(defvar *rv-rdp* nil "the RDP whose drawing comes here")
(defvar *rv-counts* nil "(((kind . why) . n) ...): kind :mapped, :approx or :refused")
(defvar *rv-writes* 0 "register writes")
(defvar *rv-lfb-up* 0 "pixels written through the LFB (images loaded)")
(defvar *rv-lfb-down* 0 "pixels read through the LFB (images written back)")
(defvar *rv-texels* 0 "texels downloaded")
(defvar *rv-software* nil "the RDP's own drawing functions: (fill-rect triangle tex-rect)")
(defparameter *rv-reload* :list "when the Voodoo's copy of an image is dropped: :list (at Sync Full)")
(defparameter *rv-prove* nil "prove each combiner match's bound (VD2-PROVE)")

(defun rv-count (kind why)
  (let* ((k (cons kind why)) (e (assoc k *rv-counts* :test #'equal)))
    (if e (incf (cdr e)) (push (cons k 1) *rv-counts*))
    nil))

(defun rv-reg-address (name)
  (second (vd-find-register (vd-build-table) name)))

(defvar *rv-shadow* (make-hash-table :test #'equal) "the state registers as last written")

(defun rv-w (name v &optional (chip 0))
  "a register write through VD-OUT (src/isa/voodoo/display.lisp: the card, or the reference
   *VD-REF*); CHIP 2: TMU0 alone"
  (incf *rv-writes*)
  (setf (gethash (cons name chip) *rv-shadow*) (logand v #xFFFFFFFF))
  (vd-out (logior (rv-reg-address name) (ash chip 10)) (logand v #xFFFFFFFF)))

(defun rv-ws (name v &optional (chip 0))
  "a state register written when its value changes"
  (unless (eql (logand v #xFFFFFFFF) (gethash (cons name chip) *rv-shadow*)) (rv-w name v chip)))

(defun rv-lfb-out (x y c0 c1)
  "pixels (X, Y) and (X + 1, Y), X even, through the LFB ([SST1] 5.20: X in address bits
   10:1, Y in 20:11)"
  (vd-out (+ +vd-lfb-base+ (ash y 11) (ash x 1)) (logior c0 (ash c1 16))))

(defun rv-lfb-in (x y)
  "the 16-bit words of pixels (X, Y) and (X + 1, Y), X even, of lfbMode's read buffer:
   the card's LFB read, or the reference's (VD-IN reads registers only)"
  (if (= *vd-card* 1)
      (let ((w (host-vd-read32 (+ +vd-lfb-base+ (ash y 11) (ash x 1)))))
        (list (ldb (byte 16 0) w) (ldb (byte 16 16) w)))
      (list (vd-lfb-read16 *vd-ref* x y) (vd-lfb-read16 *vd-ref* (+ x 1) y))))

(defun rv-init (rdp)
  "the pair for RDP, on the display VD-DISPLAY-OPEN set up (the card or *VD-REF*: rows of
   640 pixels, 480 of them); drawing into the back buffer"
  (setq *rv-vd* *vd-ref* *rv-shadow* (make-hash-table :test #'equal) *rv-rdp* rdp *rv-counts* nil *rv-writes* 0 *rv-lfb-up* 0 *rv-lfb-down* 0
        *rv-texels* 0 *rv-ci* nil *rv-ci-loaded* nil *rv-ci-dirty* nil *rv-zi* nil *rv-zi-loaded* nil
        *rv-zi-dirty* nil *rv-tex* nil *rv-tex-gen* 0 *rv-tex-next* 0 *rv-tex-current* nil)
  (with-model (voodoo)
    (feature-case
     (:setup nil)
     (t (error "rdpvd: the pair needs the Voodoo2's clamp and texel factor (XSPE_VOODOO_MODEL=voodoo2)"))))
  nil)

;;; ---- images: the colour image in the back buffer, the Z image in the auxiliary one ------------
;;; A box is (x0 y0 x1 y1), half-open, or nil.

(defvar *rv-ci* nil "(address width) of the colour image the back buffer holds")
(defvar *rv-ci-loaded* nil) (defvar *rv-ci-dirty* nil)
(defvar *rv-zi* nil "(address width) of the Z image the auxiliary buffer holds")
(defvar *rv-zi-loaded* nil) (defvar *rv-zi-dirty* nil)

(defun rv-union (a b)
  (cond ((null a) b) ((null b) a)
        (t (list (min (first a) (first b)) (min (second a) (second b))
                 (max (third a) (third b)) (max (fourth a) (fourth b))))))

(defun rv-inside (a b)
  "is box A inside box B?"
  (or (null a) (and b (>= (first a) (first b)) (>= (second a) (second b)) (<= (third a) (third b))
                    (<= (fourth a) (fourth b)))))

(defun rv-565 (v)
  "a 5551 pixel as the 565 word whose readback (RV-5551) gives its colour again"
  (let ((r (ldb (byte 5 11) v)) (g (ldb (byte 5 6) v)) (b (ldb (byte 5 1) v)))
    (logior (ash r 11) (ash (logior (ash g 1) (ash g -4)) 5) b)))

(defun rv-5551 (v)
  "a 565 word as a 5551 pixel: green's low bit dropped, the coverage bit 1 (full coverage, the
   approximation +cvg-bit+)"
  (logior (logand v #xF800) (ash (ldb (byte 5 6) v) 6) (ash (ldb (byte 5 0) v) 1) 1))

(defun rv-lfb-mode (format read-buffer)
  (rv-ws "lfbMode" (logior (vd-set-field lfbMode write-format 0 format) (vd-set-field lfbMode write-buffer 0 1)
                           (vd-set-field lfbMode read-buffer 0 read-buffer))))

(defun rv-pixel-address (image x y)
  (logand (+ (first image) (* 2 (+ (* y (second image)) x))) #xFFFFFF))

(defun rv-on-screen (box)
  "is BOX inside the display's buffers (+VD-SCREEN-W+ x +VD-SCREEN-H+), the image's rows too?"
  (and (<= (third box) +vd-screen-w+) (<= (fourth box) +vd-screen-h+)
       (<= (isa.rdp::rdp-ci-width *rv-rdp*) +vd-screen-w+)))

(defun rv-in-rdram (a)
  (< (+ a 1) (isa.rdp::rdp-rdram-size *rv-rdp*)))

(defun rv-load (box z)
  "BOX of the colour image (Z: of the Z image) from RDRAM into the Voodoo"
  (let ((image (if z *rv-zi* *rv-ci*)))
    (rv-lfb-mode (if z 15 0) 1)
    (destructuring-bind (x0 y0 x1 y1) box
      (loop for y from y0 below y1 do
        (loop for x from (logand x0 (lognot 1)) below x1 by 2 do
          (flet ((px (x)
                   (let ((a (rv-pixel-address image x y)))
                     (cond ((not (rv-in-rdram a)) 0)
                           (z (ash (isa.rdp::z-decompress (mem-read 16 a)) -2))
                           (t (rv-565 (mem-read 16 a)))))))
            (incf *rv-lfb-up* 2)
            (rv-lfb-out x y (px x) (px (+ x 1)))))))))

(defun rv-write-back (box z)
  "BOX of the Voodoo's buffer into RDRAM: the pixels whose word differs from what RDRAM holds
   (the others keep their coverage bits)"
  (let ((image (if z *rv-zi* *rv-ci*)))
    (rv-lfb-mode 0 (if z 2 1))
    (destructuring-bind (x0 y0 x1 y1) box
      (loop for y from y0 below y1 do
        (loop for x2 from (logand x0 (lognot 1)) below x1 by 2 do
         (let ((pair (rv-lfb-in x2 y)))
          (incf *rv-lfb-down* 2)
          (dolist (x (list x2 (+ x2 1)))
          (let ((a (rv-pixel-address image x y)))
            (when (and (<= x0 x) (< x x1) (rv-in-rdram a))
              (let ((v (nth (- x x2) pair)) (old (mem-read 16 a)))
                (if z
                    (unless (= v (ash (isa.rdp::z-decompress old) -2))
                      ;; the depth range is not kept: written back as 0 (+z-range+)
                      (isa.rdp::store16 *rv-rdp* a (isa.rdp::z-compress (ash v 2)) 0))
                    (unless (= v (rv-565 old))
                      (isa.rdp::store16 *rv-rdp* a (rv-5551 v) 3)))))))))))))

(defun rv-flush ()
  "what the Voodoo drew written back into RDRAM"
  (when *rv-ci-dirty* (rv-write-back *rv-ci-dirty* nil) (setq *rv-ci-dirty* nil))
  (when *rv-zi-dirty* (rv-write-back *rv-zi-dirty* t) (setq *rv-zi-dirty* nil))
  nil)

(defun rv-drop ()
  "written back, and the Voodoo's copies dropped (RDRAM may change under them)"
  (rv-flush)
  (setq *rv-ci-loaded* nil *rv-zi-loaded* nil)
  nil)

(defun rv-bind (box z)
  "the image (Z: the Z image) bound, BOX of it loaded and marked as drawn"
  (let* ((r *rv-rdp*)
         (key (if z (list (isa.rdp::rdp-z-image r) (isa.rdp::rdp-ci-width r))
                  (list (isa.rdp::rdp-ci-addr r) (isa.rdp::rdp-ci-width r)))))
    (unless (equal key (if z *rv-zi* *rv-ci*))
      (rv-flush)
      (if z (setq *rv-zi* key *rv-zi-loaded* nil) (setq *rv-ci* key *rv-ci-loaded* nil)))
    (unless (rv-inside box (if z *rv-zi-loaded* *rv-ci-loaded*))
      (rv-flush)
      (let ((u (rv-union box (if z *rv-zi-loaded* *rv-ci-loaded*))))
        (rv-load u z)
        (if z (setq *rv-zi-loaded* u) (setq *rv-ci-loaded* u))))
    (if z
        (setq *rv-zi-dirty* (rv-union *rv-zi-dirty* box))
        (setq *rv-ci-dirty* (rv-union *rv-ci-dirty* box)))
    nil))

(defun rv-sync-full ()
  "Sync Full: everything drawn is in RDRAM; with *RV-RELOAD* :list the copies are dropped"
  (if (eq *rv-reload* :list) (rv-drop) (rv-flush)))

;;; ---- the scissor -------------------------------------------------------------------------------

(defun rv-scissor-box ()
  "the scissor (10.2) as pixels: those whose top-left sample is inside, within the image's
   width"
  (let ((r *rv-rdp*))
    (list (ash (+ (isa.rdp::rdp-scissor-xh r) 3) -2) (ash (+ (isa.rdp::rdp-scissor-yh r) 3) -2)
          (min (ash (+ (isa.rdp::rdp-scissor-xl r) 3) -2) (isa.rdp::rdp-ci-width r))
          (ash (+ (isa.rdp::rdp-scissor-yl r) 3) -2))))

(defun rv-box-and (a b)
  (let ((x0 (max (first a) (first b))) (y0 (max (second a) (second b)))
        (x1 (min (third a) (third b))) (y1 (min (fourth a) (fourth b))))
    (and (< x0 x1) (< y0 y1) (list x0 y0 x1 y1))))

(defun rv-clip (box)
  (rv-ws "clipLeftRight" (logior (ash (first box) 16) (third box)))
  (rv-ws "clipLowYHighY" (logior (ash (second box) 16) (fourth box))))

;;; ---- the software path ----------------------------------------------------------------------------

(defun rv-software (which why &rest args)
  "the RDP's own rasteriser draws it, into RDRAM (the Voodoo's copies written back first)"
  (rv-count :refused why)
  (rv-drop)
  (apply (ecase which (:fill (first *rv-software*)) (:triangle (second *rv-software*)) (:tex-rect (third *rv-software*)))
         *rv-rdp* args))

;;; ---- the combiner as an expression -----------------------------------------------------------------
;;; One channel of the RDP's combiner ([AETHER64] rdp_raster.c, src/isa/rdp/pixel.lisp COMBINE)
;;; as an expression of *VD2-INPUTS*: a cycle's colour is ((A - B) * C + D * 256 + 128) masked
;;; to 17 bits, the next cycle's COMBINED its bits 16:8, the output those clamped (CLAMP9: 100h
;;; - 17Fh to 255, 180h - 1FFh to 0); its alpha the same, shifted before the mask. The inputs
;;; are 8 bits but ONE (256) and a cycle's result (9 bits: EXT9 for A, B, D, SIGN9 for C).
;;; The selectors are the RDP's own (RGB-IN, ALPHA-IN). The constants:
;;;
;;;   prim, env (RGB)          K0 and K1, in the order the placement gives
;;;   prim alpha, env alpha,   K0A and K1A, as the placement gives, else their value
;;;   the prim LOD fraction
;;;   K4, K5, one, zero        their value; the LOD fraction 0 (the RDP's gap +gap-lod+)
;;;   noise, the keys          refused (the reason RV-CC-EXPR returns)

(defun rv-ext9 (v) `(- ,v (* 512 (ash (+ ,v 128) -9))))
(defun rv-sign9 (v) `(- ,v (* 512 (ash ,v -8))))
(defun rv-clamp9 (v) `(min 255 (max 0 ,(rv-ext9 v))))

(defun rv-cc-selectors (cm cycle)
  "the bank places of combine word CM's cycle CYCLE: (a b c d aa ab ac ad)"
  (macrolet ((rgb (slot pos width) `(isa.rdp::rgb-in ,slot (ldb (byte ,width ,pos) cm)))
             (alpha (slot pos) `(isa.rdp::alpha-in ,slot (ldb (byte 3 ,pos) cm))))
    (if (= cycle 0)
        (list (rgb 0 52 4) (rgb 1 28 4) (rgb 2 47 5) (rgb 3 15 3) (alpha 0 44) (alpha 1 12) (alpha 2 41) (alpha 3 9))
        (list (rgb 0 37 4) (rgb 1 24 4) (rgb 2 32 5) (rgb 3 6 3) (alpha 0 21) (alpha 1 3) (alpha 2 18) (alpha 3 0)))))

(defun rv-placements (cm two)
  "the placements of the constants a combine word reads: plists of :prim :env (K0 or K1) and
   :prim-a :env-a :lod-frac (K0A, K1A, or absent: its value)"
  (let ((alphas nil))
    (dolist (cycle (if two '(0 1) '(1)))
      (let ((s (rv-cc-selectors cm cycle)))
        (loop for i from 0 below 8 for k in s
              do (let ((name (cond ((= k isa.rdp::+cc-prim-a+) :prim-a) ((= k isa.rdp::+cc-env-a+) :env-a)
                                   ((= k isa.rdp::+cc-prim-lod-frac+) :lod-frac)
                                   ((and (>= i 4) (= k isa.rdp::+cc-prim+)) :prim-a)
                                   ((and (>= i 4) (= k isa.rdp::+cc-env+)) :env-a))))
                   (when name (pushnew name alphas))))))
    (setq alphas (reverse alphas))
    (let ((out nil))
      (dolist (rgb '((:prim k0 :env k1) (:prim k1 :env k0)))
        (let ((assigns (case (length alphas)
                         (0 '(nil))
                         (1 `((,(first alphas) k0a) (,(first alphas) k1a)))
                         (t `((,(first alphas) k0a ,(second alphas) k1a) (,(first alphas) k1a ,(second alphas) k0a))))))
          (dolist (a assigns) (push (append rgb a) out))))
      (values (nreverse out) (length alphas)))))

(defun rv-cc-cycles (rdp cm cycles placement combined combined-a tx ta)
  "CYCLES (a list of 0 and 1) of combine word CM run in order on the inputs, COMBINED and
   COMBINED-A the first one's, TX TA the texel's -> (values colour alpha why): the last
   cycle's outputs, 9 bits, not clamped; WHY a reason when an input cannot be described"
  (let ((why nil) (colour nil) (alpha nil)
        (prim (ldb (byte 8 0) (isa.rdp::rdp-prim rdp))) (env (ldb (byte 8 0) (isa.rdp::rdp-env rdp)))
        (lod (isa.rdp::rdp-prim-lod-frac rdp)) (kv (isa.rdp::rdp-convert rdp)))
    (flet ((const (name value) (or (getf placement name) value)))
      (labels ((in (k alpha-channel)
                 (cond ((= k isa.rdp::+cc-combined+) (if alpha-channel combined-a combined))
                       ((or (= k isa.rdp::+cc-tex0+) (= k isa.rdp::+cc-tex1+)) (if alpha-channel ta tx))
                       ((= k isa.rdp::+cc-prim+) (if alpha-channel (const :prim-a prim) (getf placement :prim)))
                       ((= k isa.rdp::+cc-env+) (if alpha-channel (const :env-a env) (getf placement :env)))
                       ((= k isa.rdp::+cc-shade+) (if alpha-channel 'sa 'sh))
                       ((= k isa.rdp::+cc-one+) 256)
                       ((= k isa.rdp::+cc-zero+) 0)
                       ((= k isa.rdp::+cc-noise+) (setq why "the combiner's noise") 0)
                       ((or (= k isa.rdp::+cc-key-center+) (= k isa.rdp::+cc-key-scale+))
                        (if alpha-channel 0 (progn (setq why "the combiner's key centre or scale") 0)))
                       ((= k isa.rdp::+cc-k4+) (isa.rdp::sign9 (aref kv 4)))
                       ((= k isa.rdp::+cc-k5+) (isa.rdp::sign9 (aref kv 5)))
                       ((= k isa.rdp::+cc-combined-a+) combined-a)
                       ((or (= k isa.rdp::+cc-tex0-a+) (= k isa.rdp::+cc-tex1-a+)) ta)
                       ((= k isa.rdp::+cc-prim-a+) (const :prim-a prim))
                       ((= k isa.rdp::+cc-env-a+) (const :env-a env))
                       ((= k isa.rdp::+cc-shade-a+) 'sa)
                       ((= k isa.rdp::+cc-lod-frac+) 0)
                       ((= k isa.rdp::+cc-prim-lod-frac+) (const :lod-frac lod))
                       (t (setq why "a combiner input") 0)))
               (e9 (x) (if (or (integerp x) (symbolp x)) x (rv-ext9 x)))
               (s9 (x) (if (or (integerp x) (symbolp x)) x (rv-sign9 x))))
        (dolist (cycle cycles)
          (destructuring-bind (a b c d aa ab ac ad) (rv-cc-selectors cm cycle)
            (setq colour `(ash (logand (+ (* (- ,(e9 (in a nil)) ,(e9 (in b nil))) ,(s9 (in c nil)))
                                          (* 256 ,(e9 (in d nil))) 128)
                                       #x1FFFF)
                               -8)
                  alpha `(logand (ash (+ (* (- ,(e9 (in aa t)) ,(e9 (in ab t))) ,(s9 (in ac t))) (* 256 ,(e9 (in ad t))) 128) -8)
                                 #x1FF)
                  combined colour combined-a alpha)))
        (values colour alpha why)))))

(defun rv-cc-expr (rdp cm two placement)
  "the combiner's output channels, clamped -> (values colour alpha why)"
  (multiple-value-bind (c a why) (rv-cc-cycles rdp cm (if two '(0 1) '(1)) placement 0 0 'tx 'ta)
    (values (rv-clamp9 c) (rv-clamp9 a) why)))

(defun rv-uses (expr syms)
  "does EXPR read one of SYMS?"
  (cond ((symbolp expr) (and expr (member expr syms) t))
        ((consp expr) (or (rv-uses (car expr) syms) (rv-uses (cdr expr) syms)))
        (t nil)))

(defun rv-isel (expr)
  "EXPR with the inputs' names in isel's package (*VD2-INPUTS*)"
  (cond ((and expr (symbolp expr))
         (or (find (symbol-name expr) isel::*vd2-inputs* :key #'symbol-name :test #'string=) expr))
        ((consp expr) (cons (rv-isel (car expr)) (rv-isel (cdr expr))))
        (t expr)))

(defun rv-eval (expr in) (isel::vd-guest-eval expr in isel::*vd2-inputs*))

;;; ---- the combiner's plan ---------------------------------------------------------------------------
;;; Tried in order, the first exact one taken, else the least error:
;;;   :direct    the guest's channels on the units, the constants in color0 / color1
;;;   :bake      no shade in either channel: the whole combiner run on each texel (the texture
;;;              becomes its result) or, without texels, a constant in color1
;;;   :bake0     two cycles, the first without shade, the second without texels: the first
;;;              run on each texel, the second on the units with COMBINED the texel
;;; -> (:kind k :colour c :alpha a :placement p :error (ec ea) :bake (colour alpha) :why w),
;;; memoised by the combine word, the cycle type, the alpha target and the values the
;;; expressions hold as numbers.

(defvar *rv-cc-memo* (make-hash-table :test #'equal))

(defvar *rv-shades* '(0 1 2) "the shade's forms allowed (only 0 when the fog unit reads the shade alpha)")

(defun rv-match (colour alpha placement kind bake)
  "VD2-MATCH of two expressions"
  (setq colour (rv-isel colour) alpha (rv-isel alpha))
  (let ((m (isel::vd2-match (lambda (in) (rv-eval colour in)) (lambda (in) (rv-eval alpha in)) :shades *rv-shades*)))
    (list :kind kind :colour (getf m :colour) :alpha (getf m :alpha) :placement placement
          :error (getf m :error) :bake bake :guest (list colour alpha))))

(defun rv-better (a b)
  "the plan of the lesser largest error (A when equal)"
  (cond ((null b) a) ((null a) b)
        ((<= (apply #'max (getf a :error)) (apply #'max (getf b :error))) a)
        (t b)))

(defun rv-cc-plan (rdp alpha-target)
  "the combiner's plan for the primitive in RDP's context; ALPHA-TARGET :combined (the alpha
   unit computes the combiner's alpha) or :shade (the shade alpha: the blender's A)"
  (let* ((cm (isa.rdp::rdp-combine rdp)) (two (= (isa.rdp::other-bits rdp 53 52) isa.rdp::+cycle-2+))
         (placements (rv-placements cm two))
         (alphas (nth-value 1 (rv-placements cm two)))
         ;; the values held as numbers: K4, K5, and the alpha constants when there are three
         (key (list cm two alpha-target *rv-shades* (aref (isa.rdp::rdp-convert rdp) 4) (aref (isa.rdp::rdp-convert rdp) 5)
                    (and (> alphas 2) (list (ldb (byte 8 0) (isa.rdp::rdp-prim rdp)) (ldb (byte 8 0) (isa.rdp::rdp-env rdp))
                                            (isa.rdp::rdp-prim-lod-frac rdp))))))
    (or (gethash key *rv-cc-memo*)
        (setf (gethash key *rv-cc-memo*)
              (let ((best nil))
                (block search
                  (dolist (p placements)
                    (multiple-value-bind (c a why) (rv-cc-expr rdp cm two p)
                      (when why (return-from search (setq best (list :kind :refused :why why))))
                      (when (eq alpha-target :shade) (setq a 'sa))
                      (setq best (rv-better best (rv-match c a p :direct nil)))
                      (when (equal (getf best :error) '(0 0)) (return-from search))))
                  ;; no shade at all: baked
                  (let ((p (first placements)))
                    (multiple-value-bind (c a) (rv-cc-expr rdp cm two p)
                      (when (eq alpha-target :shade) (setq a 'sa))
                      (unless (rv-uses (list c a) '(sh sa))
                        (if (rv-uses (list c a) '(tx ta))
                            (setq best (rv-better (rv-match 'tx (if (eq alpha-target :shade) 'sa 'ta) p :bake (list c a)) best))
                            (setq best (rv-better (rv-match 'k1 (if (eq alpha-target :shade) 'sa 'k1a) p :bake (list c a)) best)))
                        (return-from search))
                      ;; two cycles: the first without shade, the second without texels
                      (when two
                        (multiple-value-bind (c0 a0) (rv-cc-cycles rdp cm '(0) p 0 0 'tx 'ta)
                          (multiple-value-bind (c1 a1) (rv-cc-cycles rdp cm '(1) p 'tx 'ta 'texel 'texel-a)
                            (when (and (not (rv-uses (list c0 a0) '(sh sa)))
                                       (not (rv-uses (list c1 a1) '(texel texel-a))))
                              (setq best (rv-better (rv-match (rv-clamp9 c1) (if (eq alpha-target :shade) 'sa (rv-clamp9 a1))
                                                              p :bake0 (list c0 a0))
                                                    best))))))))
                  ;; the shade a factor of the rest: the rest baked at full shade, the units
                  ;; modulating it by the shade (the error measured against the guest)
                  (when (and best (not (eq (getf best :kind) :refused)) (> (apply #'max (getf best :error)) 2))
                    (let ((p (first placements)))
                      (multiple-value-bind (c a) (rv-cc-expr rdp cm two p)
                        (when (eq alpha-target :shade) (setq a 'sa))
                        (let ((m (rv-shade-factor c a p alpha-target)))
                          (when m (setq best (rv-better best m))))))))
                best)))))

(defun rv-shade-factor (c a placement alpha-target)
  "a plan for C and A as (the rest at shade 255) times the shade: :bake, or nil"
  (let* ((c255 (subst 255 'sh (subst 255 'sa c))) (a255 (if (eq alpha-target :shade) 'sa (subst 255 'sh (subst 255 'sa a))))
         (hc (if (rv-uses c '(sh)) '(ash (* tx (+ sh 1)) -8) 'tx))
         (ha (cond ((eq alpha-target :shade) 'sa) ((rv-uses a '(sa)) '(ash (* ta (+ sa 1)) -8)) (t 'ta)))
         (m (rv-match hc ha placement :bake (list c255 a255))))
    (when (and m (not (eq (getf m :kind) :refused)))
      ;; the error of the whole: the guest against the baked rest times the shade
      (let ((gc (rv-isel c)) (ga (rv-isel a)) (bc (rv-isel c255)) (ba (rv-isel a255)) (ec 0) (ea 0))
        (dolist (in isel::*vd2-samples*)
          (let* ((sh (third in)) (sa (fourth in))
                 (tc (min 255 (max 0 (rv-eval bc in)))) (tA (min 255 (max 0 (rv-eval ba in)))))
            (setq ec (max ec (abs (- (min 255 (max 0 (rv-eval gc in))) (if (eq hc 'tx) tc (ash (* tc (+ sh 1)) -8))))))
            (unless (eq alpha-target :shade)
              (setq ea (max ea (abs (- (min 255 (max 0 (rv-eval ga in))) (if (eq ha 'ta) tA (ash (* tA (+ sa 1)) -8)))))))))
        (setf (getf m :error) (list ec ea))
        m))))


;;; ---- the blender -------------------------------------------------------------------------------------
;;; The RDP's blender ([AETHER64], src/isa/rdp/pixel.lisp SHADE-PIXEL's tail: BLEND-CYCLE on a
;;; scratch RDP with the primitive's modes) on one channel of a non-antialiased pixel of full
;;; coverage: P the combiner's colour, PA its alpha, SA the shade alpha, M the stored pixel's
;;; five bits. The Voodoo's side is the reference's own VD-FOG and VD-BLEND on a scratch
;;; Voodoo ([SST1] 5.17, 5.18). The search: the fog unit off, or on with the iterated alpha as
;;; its factor and the fog colour; alphaMode's blend off, or on with every source and
;;; destination factor that does not read the auxiliary buffer (it holds depth); the source
;;; alpha the combiner's or the shade's. Each on the samples, in five-bit steps as stored; the
;;; first exact one, else the least largest error.
;;; -> (:fog f :blend (sf df) or nil :alpha :combined/:shade :error e)

(defvar *rv-brdp* nil)
(defvar *rv-bvd* nil)
(defvar *rv-blend-memo* (make-hash-table :test #'equal))
(defparameter *rv-blend-p* '(0 40 100 170 255))
(defparameter *rv-blend-a* '(0 50 128 200 255))
(defparameter *rv-blend-m* '(0 9 20 31))

(defun rv-guest-blend (s p pa sa m5)
  "the RDP's blender on the scratch RDP S: one channel, five bits as stored without dither"
  (let* ((px (isa.rdp::rdp-px s)) (bl (isa.rdp::px-bl px)) (bm (isa.rdp::px-blm px))
         (two (= (isa.rdp::px-cycle px) isa.rdp::+cycle-2+)) (last (if two 1 0)) (k (* 4 last)) (r 0))
    (isa.rdp::set-colour bl 0 p p p pa)
    (isa.rdp::set-colour bl (* 4 isa.rdp::+bl-mem+) (ash m5 3) (ash m5 3) (ash m5 3) #xE0)
    (setf (isa.rdp::px-shade-a px) sa (isa.rdp::px-zsa px) 0 (isa.rdp::px-zsb px) 0)
    (when two
      (isa.rdp::blend-cycle s 0 0 (* 4 isa.rdp::+bl-blended+))
      (setf (aref bl (+ (* 4 isa.rdp::+bl-blended+) 3)) (aref bl 3)))
    (let ((opaque (and (= (isa.rdp::px-partial-reject px) 1) (>= (aref bl 3) #xFF))))
      (if (or (= (isa.rdp::px-force-blend px) 0) opaque)
          (setq r (aref bl (isa.rdp::blend-source bm k 0 last)))
          (progn (isa.rdp::blend-cycle s last 0 (* 4 isa.rdp::+bl-out+))
                 (setq r (aref bl (* 4 isa.rdp::+bl-out+))))))
    (ash (logand r #xFF) -3)))

(defun rv-host-blend (v fog blend asrc p pa sa m5)
  "the Voodoo's fog and blend on the scratch Voodoo V: one channel, five bits"
  (let* ((a (if (eq asrc :shade) sa pa))
         (colour (vd-argb a p p p))
         (fogged (if fog (vd-fog v colour 0 0 sa) colour))
         (dst (vd-expand565 (logior (ash m5 11) (ash (logior (ash m5 1) (ash m5 -4)) 5) m5)))
         (out (if blend (vd-blend v fogged colour dst #xFF) fogged)))
    (ash (vd-ch out 2) -3)))

(defun rv-blend-plan (rdp)
  "the blender's plan for the primitive in RDP's context (RV-BLEND-PLAN's header)"
  (let* ((om (isa.rdp::rdp-other-modes rdp))
         (key (list (ldb (byte 16 16) om) (ldb (byte 1 14) om) (ldb (byte 2 52) om) (ldb (byte 1 0) om)
                    (isa.rdp::rdp-blend rdp) (isa.rdp::rdp-fog rdp))))
    (or (gethash key *rv-blend-memo*)
        (setf (gethash key *rv-blend-memo*) (rv-blend-search rdp)))))

(defun rv-blend-search (rdp)
  (unless *rv-brdp* (setq *rv-brdp* (isa.rdp::make-rdp) *rv-bvd* (make-vd)))
  (let ((s *rv-brdp*) (v *rv-bvd*) (fogc (isa.rdp::rdp-fog rdp)) (samples nil) (want nil)
        (best nil) (best-e nil))
    (setf (isa.rdp::rdp-other-modes s) (isa.rdp::rdp-other-modes rdp) (isa.rdp::rdp-blend s) (isa.rdp::rdp-blend rdp)
          (isa.rdp::rdp-fog s) fogc (isa.rdp::rdp-combine s) #xFFFFFFFFFFFFFF (isa.rdp::rdp-ci-size s) isa.rdp::+siz-16+)
    (isa.rdp::px-init s 0 0)
    (dolist (p *rv-blend-p*)
      (dolist (pa *rv-blend-a*)
        (dolist (sa *rv-blend-a*)
          (dolist (m *rv-blend-m*)
            (push (list p pa sa m) samples)
            (push (rv-guest-blend s p pa sa m) want)))))
    (setf (vd-r v "fogColor") (logior (ash (ldb (byte 8 24) fogc) 16) (ash (ldb (byte 8 16) fogc) 8) (ldb (byte 8 8) fogc))
          (vd-r v "fbzMode") 0)
    (block search
      (dolist (asrc '(:combined :shade))
        (dolist (fog '(nil t))
          (setf (vd-r v "fogMode") (if fog (logior (vd-set-field fogMode enable 0 1) (vd-set-field fogMode fogalpha 0 1)) 0))
          (dolist (b (cons nil (loop for sf in '(1 5 4 0 2 6 15) append
                                     (loop for df in '(5 1 4 0 2 6 15) collect (list sf df)))))
            (when b
              (setf (vd-r v "alphaMode") (logior (vd-set-field alphaMode alpha-blend 0 1)
                                                 (vd-set-field alphaMode src-rgb 0 (first b))
                                                 (vd-set-field alphaMode dst-rgb 0 (second b)))))
            (let ((e 0))
              (loop for x in samples for w in want while (<= e (or best-e 1000))
                    do (setq e (max e (abs (- w (apply #'rv-host-blend v fog b asrc x))))))
              (when (or (null best-e) (< e best-e))
                (setq best (list :fog fog :blend b :alpha asrc) best-e e)
                (when (= e 0) (return-from search))))))))
    (append best (list :error best-e))))

;;; ---- textures --------------------------------------------------------------------------------------
;;; A tile as a Voodoo texture of W x H texels (powers of two, up to 256, aspect up to 8:1:
;;; [SST1] 5.51), texel (u, v) the RDP's texel of the coordinates u, v (relative to SL, TL) as
;;; its texture unit (src/isa/rdp/tmem.lisp TEX-PIPELINE, point sampled) addresses them:
;;;
;;;   clamped   (the tile's clamp bit, or mask 0): u held to 0..(SH - SL); W the power of two
;;;             at or above that, the texels past it the last one's, the Voodoo clamping at
;;;             W - 1: the RDP's clamp, exact for whole-texel SL, SH
;;;   wrapped   u masked (mirrored) to the tile's mask: W the period, 2^mask (2^(mask + 1)
;;;             mirrored), the Voodoo wrapping at W: exact
;;;   copy      copy mode masks without clamping: W the period, or with mask 0 the power of two
;;;             that holds the rectangle's coordinates
;;;
;;; A dimension below an eighth of the other is repeated up to it (its texels are periodic or
;;; clamped, so nothing changes). The texels come from FETCH-POINT (through the palette when
;;; there is one), then, when the combiner is baked, from the baked expression on each. The
;;; format is the first of A8, I8, AI44, RGB565, ARGB1555, AI88, ARGB4444 whose decode
;;; (VD-TEXEL-DECODE, [SST1] 5.50's table) gives every texel back; failing all, the 16-bit one
;;; of the least largest error (counted: +texel-precision+). Cached: by the TMEM generation
;;; (loads bump it) and the tile's parameters, then by the texels themselves.

(defvar *rv-tex* nil "the cache: hash tables (:params ...) and (:texels ...)")
(defvar *rv-tex-gen* 0 "bumped by every TMEM load")
(defvar *rv-tex-next* 0 "the next free byte of TMU0's memory")
(defvar *rv-tex-current* nil "the texture TMU0's registers hold")

(defun rv-pow2 (n) (let ((w 1)) (loop while (< w n) do (setq w (* w 2))) w))
(defun rv-log2 (n) (- (integer-length n) 1))

(defun rv-axis (rdp tile t-axis copy window)
  "(size clamp mask mirror ext off) of the S or T axis of TILE, or a reason: the Voodoo's
   texel U is the RDP's U + OFF (relative to SL). WINDOW (first count): the texels the
   primitive reaches, when known (no perspective): a clamped axis wider than 256 texels, or
   copy mode's unmasked one, holds those only"
  (flet ((tv (acc) (aref (funcall acc rdp) tile)))
    (let* ((mask (tv (if t-axis #'isa.rdp::rdp-t-mask-t #'isa.rdp::rdp-t-mask-s)))
           (mirror (tv (if t-axis #'isa.rdp::rdp-t-mirror-t #'isa.rdp::rdp-t-mirror-s)))
           (clamp (and (not copy) (or (= 1 (tv (if t-axis #'isa.rdp::rdp-t-clamp-t #'isa.rdp::rdp-t-clamp-s))) (= mask 0))))
           (lo (tv (if t-axis #'isa.rdp::rdp-t-tl #'isa.rdp::rdp-t-sl)))
           (hi (tv (if t-axis #'isa.rdp::rdp-t-th #'isa.rdp::rdp-t-sh)))
           (ext (max 0 (- (ash hi -2) (ash lo -2))))
           (off 0)
           (size (cond ((and clamp (or (<= ext 255) (null window))) (rv-pow2 (+ ext 1)))
                       (clamp
                        ;; the part of 0..EXT the primitive reaches
                        (let* ((a (min (max (first window) 0) ext))
                               (b (min (max (+ (first window) (second window) -1) 0) ext)))
                          (setq off a)
                          (rv-pow2 (+ (- b a) 1))))
                       ((> mask 0) (ash 1 (+ (min mask 10) (if (= mirror 1) 1 0))))
                       (window (setq off (first window)) (rv-pow2 (second window)))
                       (t 512))))
      (if (> size 256)
          "a texture of more than 256 texels across"
          (list size clamp mask mirror ext off)))))

(defun rv-coord (axis u)
  "the RDP's texel coordinate for the Voodoo's U on AXIS"
  (destructuring-bind (size clamp mask mirror ext off) axis
    (declare (ignore size))
    (let* ((u (+ u off)) (x (if clamp (min (max u 0) ext) u)) (d 0))
      (declare (ignorable d))
      (isa.rdp::mask-coord x d mask mirror nil))))

(defun rv-texel (rdp tile u v)
  "the RDP's texel at its coordinates U, V of TILE as (r g b a)"
  (isa.rdp::fetch-point rdp tile u v (isa.rdp::other-bit rdp 47) 0)
  (let ((tp (isa.rdp::px-tp (isa.rdp::rdp-px rdp))))
    (list (logand (aref tp 0) #xFF) (logand (aref tp 1) #xFF) (logand (aref tp 2) #xFF) (logand (aref tp 3) #xFF))))

(defun rv-encode (format c)
  "texel C (r g b a) in a Voodoo FORMAT ([SST1] 5.50)"
  (destructuring-bind (r g b a) c
    (case format
      (2 a) (3 r) (4 (logior (ash (ash a -4) 4) (ash r -4)))
      (10 (logior (ash (ash r -3) 11) (ash (ash g -2) 5) (ash b -3)))
      (11 (logior (if (>= a 128) #x8000 0) (ash (ash r -3) 10) (ash (ash g -3) 5) (ash b -3)))
      (12 (logior (ash (ash a -4) 12) (ash (ash r -4) 8) (ash (ash g -4) 4) (ash b -4)))
      (t (logior (ash a 8) r)))))

(defun rv-decode-error (format c)
  (let ((d (vd-texel-decode *rv-vd* format (rv-encode format c))))
    (max (abs (- (vd-ch d 2) (first c))) (abs (- (vd-ch d 1) (second c))) (abs (- (vd-ch d 0) (third c)))
         (abs (- (vd-ch d 3) (fourth c))))))

(defun rv-choose-format (texels)
  "-> (format error)"
  (let ((best nil) (best-e nil))
    (dolist (f '(2 3 4 10 11 13 12))
      (let ((e 0))
        (dolist (c texels) (setq e (max e (rv-decode-error f c))) (when (and best-e (>= e best-e)) (return)))
        (when (= e 0) (return-from rv-choose-format (list f 0)))
        (when (and (>= f 10) (or (null best-e) (< e best-e))) (setq best f best-e e))))
    (list best best-e)))

(defun rv-slots (placement i)
  "(k0 k0a k1 k1a) of channel I (0 red ... 3 alpha) under PLACEMENT"
  (let* ((r *rv-rdp*) (sh (- 24 (* 8 (min i 2))))
         (slots (list :k0 0 :k0a 0 :k1 0 :k1a 0)))
    (loop for (name where) on placement by #'cddr
          do (setf (getf slots (intern (symbol-name where) :keyword))
                   (case name
                     (:prim (ldb (byte 8 sh) (isa.rdp::rdp-prim r))) (:env (ldb (byte 8 sh) (isa.rdp::rdp-env r)))
                     (:prim-a (ldb (byte 8 0) (isa.rdp::rdp-prim r))) (:env-a (ldb (byte 8 0) (isa.rdp::rdp-env r)))
                     (t (isa.rdp::rdp-prim-lod-frac r)))))
    (list (getf slots :k0) (getf slots :k0a) (getf slots :k1) (getf slots :k1a))))

(defun rv-bake-texel (bake placement c)
  "the baked combiner (BAKE: colour and alpha expressions) on texel C (r g b a), channel by
   channel, the constants as PLACEMENT places them"
  (destructuring-bind (colour alpha) bake
    (flet ((ch (i x)
             (min 255 (max 0 (rv-eval (rv-isel x) (list* (nth i c) (fourth c) 0 0 (rv-slots placement i)))))))
      (list (ch 0 colour) (ch 1 colour) (ch 2 colour) (ch 3 alpha)))))

(defun rv-tex-key (rdp tile)
  (let ((out (list *rv-tex-gen* (isa.rdp::other-bits rdp 47 46))))
    (dolist (acc (list #'isa.rdp::rdp-t-format #'isa.rdp::rdp-t-size #'isa.rdp::rdp-t-line #'isa.rdp::rdp-t-tmem
                       #'isa.rdp::rdp-t-palette #'isa.rdp::rdp-t-clamp-t #'isa.rdp::rdp-t-mirror-t #'isa.rdp::rdp-t-mask-t
                       #'isa.rdp::rdp-t-clamp-s #'isa.rdp::rdp-t-mirror-s #'isa.rdp::rdp-t-mask-s
                       #'isa.rdp::rdp-t-sl #'isa.rdp::rdp-t-tl #'isa.rdp::rdp-t-sh #'isa.rdp::rdp-t-th))
      (push (aref (funcall acc rdp) tile) out))
    out))

(defun rv-texture (rdp tile copy window-s window-t bake placement)
  "TILE (with BAKE, a baked combiner, or nil) in TMU0's memory -> the cache entry
   (:base :w :h :format :lod :aspect :wider :clamp-s :clamp-t), or a reason"
  (unless *rv-tex* (setq *rv-tex* (list (make-hash-table :test #'equal) (make-hash-table :test #'equal))))
  (when (= (isa.rdp::tile-format rdp tile) isa.rdp::+fmt-yuv+)
    (return-from rv-texture "a YUV texture (the convert unit)"))
  (let* ((bake-key (and bake (list bake placement (isa.rdp::rdp-prim rdp) (isa.rdp::rdp-env rdp) (isa.rdp::rdp-prim-lod-frac rdp))))
         (key (list (rv-tex-key rdp tile) copy window-s window-t bake-key)))
    (or (gethash key (first *rv-tex*))
        (setf (gethash key (first *rv-tex*))
              (let ((as (rv-axis rdp tile nil copy window-s)) (at (rv-axis rdp tile t copy window-t)))
                (cond
                  ((stringp as) as) ((stringp at) at)
                  (t
                   (let* ((w (first as)) (h (first at))
                          (w (max w (ash h -3))) (h (max h (ash w -3)))
                          (texels nil))
                     (dotimes (v h)
                       (dotimes (u w)
                         (let ((c (rv-texel rdp tile (rv-coord as u) (rv-coord at v))))
                           (push (if bake (rv-bake-texel bake placement c) c) texels))))
                     (setq texels (nreverse texels))
                     (let* ((fe (rv-choose-format texels)) (format (first fe))
                            (ckey (list w h format (mapcar (lambda (c) (rv-encode format c)) texels))))
                       (when (> (second fe) 0) (rv-count :approx "+texel-precision+: no Voodoo format holds the texels"))
                       (list* :off-s (sixth as) :off-t (sixth at)
                              (copy-list
                               (or (gethash ckey (second *rv-tex*))
                                   (setf (gethash ckey (second *rv-tex*))
                                         (rv-upload w h format (fourth ckey) (second as) (second at)))))))))))))))

(defun rv-tmu-regs (e)
  "TMU0's textureMode, tLOD, texBaseAddr for cache entry E"
  (destructuring-bind (&key base w h format lod aspect wider clamp-s clamp-t persp bilinear &allow-other-keys) e
    (declare (ignore w h))
    (rv-ws "textureMode"
           (logior (vd-set-field textureMode tpersp-st 0 (if persp 1 0))
                   (vd-set-field textureMode tclamps 0 (if clamp-s 1 0)) (vd-set-field textureMode tclampt 0 (if clamp-t 1 0))
                   (vd-set-field textureMode tformat 0 format)
                   (vd-set-field textureMode tminfilter 0 (if bilinear 1 0))
                   (vd-set-field textureMode tmagfilter 0 (if bilinear 1 0))
                   ;; the texture combine units pass the texel: (0 - local) ... + local
                   (vd-set-field textureMode tc-zero-other 0 1) (vd-set-field textureMode tc-add-clocal 0 1)
                   (vd-set-field textureMode tca-zero-other 0 1) (vd-set-field textureMode tca-add-alocal 0 1)
                   (vd-set-field textureMode seq-8-downld 0 1))
           2)
    (rv-ws "tLOD" (logior (vd-set-field tLOD lodmin 0 (* 4 lod)) (vd-set-field tLOD lodmax 0 (* 4 lod))
                          (vd-set-field tLOD lod-aspect 0 aspect) (vd-set-field tLOD lod-s-is-wider 0 wider))
           2)
    (rv-ws "texBaseAddr" base 2)))

(defun rv-upload (w h format words clamp-s clamp-t)
  "texels WORDS (row by row) into TMU0's memory -> the cache entry"
  (let* ((lw (rv-log2 w)) (lh (rv-log2 h)) (lod (- 8 (max lw lh))) (aspect (abs (- lw lh)))
         (wider (if (>= w h) 1 0)) (bpp (vd-tex-bpp format)) (size (+ (* w h bpp) 8))
         (e (list :base 0 :w w :h h :format format :lod lod :aspect aspect :wider wider
                  :clamp-s clamp-s :clamp-t clamp-t :persp nil)))
    (when (> (+ *rv-tex-next* size 8) +vd-tex-bytes+)
      ;; the ring wraps: what was there is gone
      (setq *rv-tex-next* 0 *rv-tex* nil *rv-tex-current* nil)
      (setq *rv-tex* (list (make-hash-table :test #'equal) (make-hash-table :test #'equal)))
      (rv-count :approx "texture memory full: the cache emptied"))
    ;; texBaseAddr is level 0's address: the levels before LOD subtracted ([SST1] 8)
    (setf (getf e :base) 0)
    (rv-tmu-regs e)
    (let* ((before (vd-lod-offset *rv-vd* 0 lod))
           ;; level 0's address (BEFORE below the data) may fall on older textures: it is never read
           (at (+ (max *rv-tex-next* before) (mod (- before (max *rv-tex-next* before)) 8)))
           (base (ldb (byte 19 0) (ash (- at before) -3))))
      (setf (getf e :base) base)
      (rv-tmu-regs e)
      (setq *rv-tex-next* (+ at size) *rv-tex-current* e)
      (let ((per (if (= bpp 1) 4 2)) (row (coerce words 'vector)))
        (dotimes (v h)
          (loop for u from 0 below w by per
                do (let ((data 0))
                     (dotimes (i per)
                       (when (< (+ u i) w)
                         (setq data (logior data (ash (aref row (+ (* v w) u i)) (* i 8 bpp))))))
                     (incf *rv-writes*)
                     (vd-out (logior +vd-tex-base+ (ash lod 17) (ash v 9) (ash (floor u per) 2)) (logand data #xFFFFFFFF))))))
      (incf *rv-texels* (* w h))
      e)))

;;; ---- geometry ----------------------------------------------------------------------------------------
;;; The edges as the RDP's walker steps them (src/isa/rdp/raster.lisp WALK-EDGES): X in 16
;;; fraction bits at quarter row K, from XH and XM at the row of YH, XL at YM, each moved by its
;;; slope's quarter (the low bit cleared) a quarter row.

(defun rv-edge-x (x0 k0 dxdy k)
  "an edge's X (16 fraction bits) at K, in 64ths of a quarter row: X0 at quarter row K0,
   DXDY a row"
  (+ (logand x0 (lognot 1)) (floor (* (- k (* 64 k0)) (logand (ash dxdy -2) (lognot 1))) 64)))

(defun rv-polygon-triangles (px)
  "the primitive's edges as triangles of (x16 k) corners: X with 16 fraction bits, K in 64ths
   of a quarter row. Where the minor edge is on the wrong side of the major one the RDP draws
   nothing (WALK-EDGES' crossed quarter rows): those rows are cut off"
  (let* ((yh (isa.rdp::px-e-yh px)) (ym (isa.rdp::px-e-ym px)) (yl (isa.rdp::px-e-yl px))
         (ys (isa.rdp::px-e-ystart px))
         (ym (min (max ym yh) yl))
         (xh (isa.rdp::px-e-xh px)) (xm (isa.rdp::px-e-xm px)) (xl (isa.rdp::px-e-xl px))
         (dh (isa.rdp::px-e-dxhdy px)) (dm (isa.rdp::px-e-dxmdy px)) (dl (isa.rdp::px-e-dxldy px))
         (sign (if (= (isa.rdp::px-flip px) 1) 1 -1))
         (out nil))
    (labels ((h (k) (list (rv-edge-x xh ys dh k) k))
             (quad (k0 k1 minor)
               (push (list (h k0) (funcall minor k0) (funcall minor k1)) out)
               (push (list (h k0) (funcall minor k1) (h k1)) out))
             (segment (minor k0 k1)
               (let ((d0 (* sign (- (first (funcall minor k0)) (first (h k0)))))
                     (d1 (* sign (- (first (funcall minor k1)) (first (h k1))))))
                 (cond ((and (< d0 0) (< d1 0)) nil)
                       ((and (>= d0 0) (>= d1 0)) (quad k0 k1 minor))
                       (t
                        ;; the edges cross: the rows whose quarter row 0 has them apart, the
                        ;; quad ending (starting) a sixteenth of a row past the last (before
                        ;; the first) such row's sample, where the Voodoo samples nothing
                        (let* ((kc (+ k0 (floor (* d0 (- k1 k0)) (- d0 d1)))))
                          (if (>= d0 0)
                              (let ((ke (min k1 (+ (* 256 (floor kc 256)) 16))))
                                (when (> ke k0) (quad k0 ke minor)))
                              (let ((ks (max k0 (- (* 256 (ceiling (+ kc 1) 256)) 16))))
                                (when (< ks k1) (quad ks k1 minor))))))))))
      (when (> ym yh) (segment (lambda (k) (list (rv-edge-x xm ys dm k) k)) (* 64 yh) (* 64 ym)))
      (when (> yl ym) (segment (lambda (k) (list (rv-edge-x xl ym dl k) k)) (* 64 ym) (* 64 yl))))
    (nreverse out)))

(defun rv-vertex (c)
  "a corner (x16 k) as a Voodoo vertex in 12.4, half a pixel right and down"
  (list (+ (round (first c) 4096) 8) (+ (round (second c) 16) 8)))

;;; ---- attribute planes ----------------------------------------------------------------------------------
;;; Attribute I's value at pixel corner (x, y), times 65536: V * 65536 + DvDx * (x * 65536 - XH)
;;; + (DvDe * 65536 - DvDx * DxHDy) * (y - Y0), Y0 the row of YH: the value at the major edge
;;; on the first row, along the edge a row, across a pixel.

(defun rv-plane (px i)
  "(v65 dx dy65 xh y0) of attribute I (0-3 R G B A, 4-6 S T W, 7 Z)"
  (let ((v (aref (isa.rdp::px-e-v px) i)) (dx (aref (isa.rdp::px-e-dx px) i)) (de (aref (isa.rdp::px-e-de px) i)))
    (list (* v 65536) dx (- (* de 65536) (* dx (isa.rdp::px-e-dxhdy px)))
          (isa.rdp::px-e-xh px) (ash (isa.rdp::px-e-ystart px) -2))))

(defun rv-plane-at (p x y)
  "plane P's value times 65536 at pixel (X, Y)"
  (destructuring-bind (v65 dx dy65 xh y0) p
    (+ v65 (* dx (- (* x 65536) xh)) (* dy65 (- y y0)))))

(defun rv-params (px planes ax ay)
  "the Voodoo's start (at vertex A's pixel) and gradients of PLANES, each (name scale-fn plane)
   -> written"
  (declare (ignore px))
  (let ((x (ash ax -4)) (y (ash ay -4)))
    (dolist (p planes)
      (destructuring-bind (start ddx ddy fn) p
        (destructuring-bind (s dx dy) (funcall fn x y)
          (rv-w start s) (rv-w ddx dx) (rv-w ddy dy))))))

(defun rv-scale (plane shift &optional (mul 1))
  "a function of the pixel giving (start d/dx d/dy) of PLANE, each times MUL / 2^SHIFT (the
   start and d/dy are times 65536 in the plane)"
  (lambda (x y)
    (list (ash (* mul (rv-plane-at plane x y)) (- (+ shift 16))) (ash (* mul (second plane)) (- shift))
          (ash (* mul (third plane)) (- (+ shift 16))))))

(defun rv-tex-scale (s w persp shift sl lod)
  "the Voodoo's S (or T) register plane, 14.18 in level 0's texels ([SST1] 5.7: the texture at
   level LOD has 2^LOD of them a texel): from the RDP's S (21 fraction bits of a texel in 10.5,
   shifted by the tile's SHIFT) less SL (10.2); with perspective over W (the W plane at a
   quarter): S * M / 16 - SL * W / 65536"
  (flet ((m (v) (ash (if (< shift 11) (ash v (- shift)) (ash v (- 16 shift))) lod)))
    (let ((sl (ash sl lod)))
      (lambda (x y)
        (let ((sv (rv-plane-at s x y)) (wv (rv-plane-at w x y)))
          (if persp
              (list (- (ash (m sv) -20) (ash (* sl wv) -32)) (- (ash (m (second s)) -4) (ash (* sl (second w)) -16))
                    (- (ash (m (third s)) -20) (ash (* sl (third w)) -32)))
              (list (- (ash (m sv) -19) (ash sl 16)) (ash (m (second s)) -3) (ash (m (third s)) -19))))))))

;;; ---- a primitive -----------------------------------------------------------------------------------------

(defun rv-argb (c a)
  "an RDP colour's #xRRGGBB (from #xRRGGBBAA C) with alpha A as the Voodoo's #xAARRGGBB"
  (logior (ash a 24) (ldb (byte 24 8) c)))

(defun rv-constants (plan)
  "color0 and color1 (#xAARRGGBB) for the combiner's PLAN"
  (let* ((pl (getf plan :placement))
         (rs (rv-slots pl 0)) (gs (rv-slots pl 1)) (bs (rv-slots pl 2)))
    (if (and (eq (getf plan :kind) :bake) (not (rv-uses (getf plan :bake) '(tx ta))))
        ;; a constant: the combiner run once, in color1
        (let ((c (rv-bake-texel (getf plan :bake) pl '(0 0 0 0))))
          (list 0 (logior (ash (fourth c) 24) (ash (first c) 16) (ash (second c) 8) (third c))))
        (list (logior (ash (second rs) 24) (ash (first rs) 16) (ash (first gs) 8) (first bs))
              (logior (ash (fourth rs) 24) (ash (third rs) 16) (ash (third gs) 8) (third bs))))))

(defun rv-colour-path (plan textured)
  "fbzColorPath for the units' configurations of PLAN"
  (let* ((c (getf plan :colour)) (a (getf plan :alpha)) (cc (getf c :controls)) (ca (getf a :controls)) (v 0))
    (macrolet ((f (field x) `(setq v (vd-set-field fbzColorPath ,field v ,x))))
      (f rgbselect (getf c :rgbselect)) (f aselect (getf c :aselect)) (f cc-localselect (getf c :localselect))
      (f cca-localselect (getf c :alocalselect))
      (f cc-zero-other (first cc)) (f cc-sub-clocal (second cc)) (f cc-mselect (third cc)) (f cc-reverse-blend (fourth cc))
      (f cc-add-clocal (logand (fifth cc) 1)) (f cc-add-alocal (ash (fifth cc) -1)) (f cc-invert-output (sixth cc))
      (f cca-zero-other (first ca)) (f cca-sub-clocal (second ca)) (f cca-mselect (third ca)) (f cca-reverse-blend (fourth ca))
      (f cca-add-clocal 0) (f cca-add-alocal (if (> (fifth ca) 0) 1 0)) (f cca-invert-output (sixth ca))
      (f texture-enable (if textured 1 0)) (f clamp 1))
    v))

(defun rv-fill-rect (w)
  "Fill Rectangle W in fill mode: fastfillCMD over its pixels, both edges in (the colour
   image's: color1; the Z image's: zaColor into the auxiliary buffer)"
  (let* ((r *rv-rdp*)
         (box (rv-box-and (list (ash (ldb (byte 12 12) w) -2) (ash (ldb (byte 12 0) w) -2)
                                (+ (ash (ldb (byte 12 44) w) -2) 1) (+ (ash (ldb (byte 12 32) w) -2) 1))
                          (rv-scissor-box)))
         (fill (isa.rdp::rdp-fill-color r)) (hi (ldb (byte 16 16) fill)) (z (= (isa.rdp::rdp-ci-addr r) (isa.rdp::rdp-z-image r))))
    (cond
      ((/= (isa.rdp::rdp-ci-size r) isa.rdp::+siz-16+)
       (rv-software :fill "fill mode into an image of 8 or 32 bits" w -1 0))
      ((/= hi (ldb (byte 16 0) fill))
       (rv-software :fill "a fill colour of two different pixels" w -1 0))
      ((null box) (rv-count :mapped "fill rectangle: nothing in the scissor"))
      ((not (rv-on-screen box)) (rv-software :fill "pixels past the Voodoo's 640 x 480" w -1 0))
      (t
       (rv-bind box z)
       (rv-clip box)
       (if z
           (progn (rv-ws "zaColor" (ash (isa.rdp::z-decompress hi) -2))
                  (rv-ws "fbzMode" (logior (vd-set-field fbzMode aux-write 0 1) (vd-set-field fbzMode draw-buffer 0 1)
                                           (vd-set-field fbzMode clip 0 1))))
           (progn (rv-ws "color1" (logior (ash (isa.rdp::expand5 (ldb (byte 5 11) hi)) 16)
                                          (ash (isa.rdp::expand5 (ldb (byte 5 6) hi)) 8)
                                          (isa.rdp::expand5 (ldb (byte 5 1) hi))))
                  (rv-ws "fbzMode" (logior (vd-set-field fbzMode rgb-write 0 1) (vd-set-field fbzMode draw-buffer 0 1)
                                           (vd-set-field fbzMode clip 0 1)))
                  (unless (logbitp 0 hi) (rv-count :approx "+cvg-bit+: a fill colour's coverage bit 0 comes back 1"))))
       (rv-w "fastfillCMD" 0)
       (rv-count :mapped (if z "fill rectangle (Z image)" "fill rectangle"))))))

(defun rv-draw (kind arg)
  "a triangle (KIND :triangle, ARG its op) or texture rectangle (:tex-rect, ARG flip) or fill
   rectangle in 1- or 2-cycle mode (:rect, ARG the word) on the Voodoo, or refused"
  (let* ((r *rv-rdp*) (px (isa.rdp::rdp-px r)) (cycle (isa.rdp::px-cycle px))
         (copy (= cycle isa.rdp::+cycle-copy+)) (om (isa.rdp::rdp-other-modes r))
         (software (case kind (:triangle :triangle) (:tex-rect :tex-rect) (t :fill)))
         (args (case kind (:rect (list arg -1 0)) (t (list arg)))))
    (macrolet ((refuse (why) `(return-from rv-draw (apply #'rv-software software ,why args))))
      (when (or (/= (isa.rdp::rdp-ci-size r) isa.rdp::+siz-16+) (/= (isa.rdp::rdp-ci-format r) isa.rdp::+fmt-rgba+))
        (refuse "a colour image other than 16-bit RGBA"))
      (when (= cycle isa.rdp::+cycle-fill+) (refuse "a fill-mode triangle"))
      (when (= (isa.rdp::px-key px) 1) (refuse "chroma key"))
      (when (and (= (isa.rdp::px-alpha-cmp px) 1) (= (isa.rdp::px-dither-alpha px) 1))
        (refuse "an alpha compare against noise"))
      (when (and (not copy) (or (= (isa.rdp::px-rgb-dither px) 2) (= (isa.rdp::px-alpha-dither px) 2)))
        (rv-count :approx "noise dither drawn with the ordered one"))
      (case kind
        (:triangle (isa.rdp::triangle-setup r arg))
        (:tex-rect (isa.rdp::tex-rect-setup r arg))
        (t (isa.rdp::rect-edges r arg)))
      (when (and copy (eq kind :tex-rect))
        ;; copy and fill mode draw the last column and row too: the edges one pixel out
        (setf (isa.rdp::px-e-xm px) (+ (logand (isa.rdp::px-e-xm px) (lognot #xFFFF)) #x10000)
              (isa.rdp::px-e-xl px) (isa.rdp::px-e-xm px)
              (isa.rdp::px-e-yl px) (+ (logand (isa.rdp::px-e-yl px) (lognot 3)) 4)
              (isa.rdp::px-e-ym px) (isa.rdp::px-e-yl px)))
      (when (and copy (/= (aref (isa.rdp::px-e-dx px) 4) (ash 4 21)))
        (if (= (aref (isa.rdp::px-e-dx px) 4) 0)
            nil
            (rv-count :approx "copy mode with DsDx other than 4: S stepped each pixel")))
      (when copy
        ;; S moves once a step of four pixels: a texel a pixel at DsDx 4
        (setf (aref (isa.rdp::px-e-dx px) 4) (ash (aref (isa.rdp::px-e-dx px) 4) -2)))
      (let* ((blend (if copy (list :fog nil :blend nil :alpha :combined :error 0) (rv-blend-plan r)))
             (*rv-shades* (if (getf blend :fog) '(0) '(0 1 2)))
             (plan (if copy
                       (list :kind :copy :colour (list :shade 0 :rgbselect 1 :aselect 1 :localselect 0 :alocalselect 0
                                                       :controls '(0 0 0 0 0 0))
                             :alpha (list :shade 0 :aselect 1 :alocalselect 0 :controls '(0 0 0 0 0 0))
                             :placement nil :error '(0 0) :guest '(tx ta))
                       (rv-cc-plan r (getf blend :alpha))))
             (textured (or copy (eq (getf plan :kind) :bake0)
                           (and (eq (getf plan :kind) :bake) (rv-uses (getf plan :bake) '(tx ta)))
                           (rv-uses (getf plan :guest) '(isel::tx isel::ta))))
             (persp (and (not copy) (= (isa.rdp::px-persp px) 1)))
             ;; the RDP filters from the texel at floor (S) (mid-texel: S - 1/2), the card
             ;; between the texels around S - 1/2: S moved half a texel
             (bilinear (and (not copy) (= (isa.rdp::other-bit r 45) 1)))
             (half (if (and bilinear (= (isa.rdp::other-bit r 44) 0)) 2 0))
             (tile (isa.rdp::px-tile px))
             (two (= cycle isa.rdp::+cycle-2+))
             (zc (and (not copy) (= (isa.rdp::px-z-cmp px) 1))) (zu (and (not copy) (= (isa.rdp::px-z-upd px) 1)))
             (clip (rv-scissor-box))
             (tris (rv-polygon-triangles px))
             (bbox nil) (tex nil))
        (when (eq (getf plan :kind) :refused) (refuse (getf plan :why)))
        (when (> (apply #'max (getf plan :error)) 0)
          (rv-count :approx (format nil "combiner within ~D (~(~A~))" (apply #'max (getf plan :error)) (getf plan :kind))))
        (when (> (getf blend :error) 0)
          (rv-count :approx (format nil "blender within ~D five-bit steps" (getf blend :error))))
        (when (and two textured (rv-tile-differs r tile))
          (rv-count :approx "+texel1+: two-cycle texel 1 taken as texel 0"))
        (when (= (isa.rdp::px-antialias px) 1) (rv-count :approx "antialiasing drawn without"))
        (when (and bilinear textured)
          (rv-count :approx "+bilinear+: the RDP's three-point filter as the card's bilinear"))
        ;; the pixels the triangles may reach
        (dolist (tri tris)
          (dolist (c tri)
            (let ((x (ash (first c) -16)) (y (ash (second c) -8)))
              (setq bbox (rv-union bbox (list x y (+ x 2) (+ y 2)))))))
        (setq bbox (and bbox (rv-box-and bbox clip)))
        (when (and bbox (not (rv-on-screen bbox))) (refuse "pixels past the Voodoo's 640 x 480"))
        (when (null bbox)
          (rv-count :mapped "primitive: nothing in the scissor")
          (return-from rv-draw nil))
        ;; the texture
        (when textured
          (let ((window-s (and (not persp) (rv-window r px tile nil bbox bilinear)))
                (window-t (and (not persp) (rv-window r px tile t bbox bilinear))))
            (setq tex (rv-texture r tile copy window-s window-t
                                  (case (getf plan :kind) (:bake (getf plan :bake)) (:bake0 (getf plan :bake)) (t nil))
                                  (getf plan :placement)))
            (when (stringp tex) (refuse tex))
            (when (and copy (= (aref (isa.rdp::rdp-t-size r) tile) isa.rdp::+siz-8+) (= (isa.rdp::other-bit r 47) 0))
              (refuse "copy mode's 8-bit texels without a palette"))))
        ;; the images
        (rv-bind bbox nil)
        (when (or zc zu) (rv-bind bbox t))
        (rv-clip clip)
        ;; the state
        (let ((consts (if copy '(0 0) (rv-constants plan))))
          (rv-ws "color0" (first consts)) (rv-ws "color1" (second consts)))
        (rv-ws "fbzColorPath" (rv-colour-path plan textured))
        (when textured
          (setf (getf tex :persp) persp (getf tex :bilinear) bilinear)
          (rv-tmu-regs tex))
        (rv-ws "fbzMode"
               (logior (vd-set-field fbzMode clip 0 1) (vd-set-field fbzMode rgb-write 0 1)
                       (vd-set-field fbzMode draw-buffer 0 1)
                       (vd-set-field fbzMode dither 0 (if (or copy (= (isa.rdp::px-rgb-dither px) 3)) 0 1))
                       (vd-set-field fbzMode depth 0 (if zc 1 0))
                       (vd-set-field fbzMode depth-func 0 (if zc (rv-depth-func px) 7))
                       (vd-set-field fbzMode aux-write 0 (if zu 1 0))
                       (vd-set-field fbzMode depth-bias 0 (if (and zc (= (isa.rdp::px-z-mode px) 3)) 1 0))))
        (when (and zc (= (isa.rdp::px-z-mode px) 3))
          (rv-count :approx "+decal+: decal depth as less-or-equal with a bias of -64")
          (rv-ws "zaColor" (logand (- 64) #xFFFF)))
        (rv-ws "alphaMode" (rv-alpha-mode px blend copy two))
        (rv-ws "fogMode" (if (getf blend :fog) (logior (vd-set-field fogMode enable 0 1) (vd-set-field fogMode fogalpha 0 1)) 0))
        (when (getf blend :fog)
          (let ((f (isa.rdp::rdp-fog r))) (rv-ws "fogColor" (ldb (byte 24 8) f))))
        ;; the planes
        (let* ((shade (getf (getf plan :colour) :shade))
               (k (case shade (1 (first (rv-constants plan))) (2 (second (rv-constants plan))) (t nil)))
               (wplane (rv-plane px 6))
               (planes
                 (append
                  (loop for i from 0 below 4 for names in '(("startR" "dRdX" "dRdY") ("startG" "dGdX" "dGdY")
                                                            ("startB" "dBdX" "dBdY") ("startA" "dAdX" "dAdY"))
                        collect (append names
                                        (list (rv-scale (rv-plane px i) 12
                                                        (if k (+ (ldb (byte 8 (if (= i 3) 24 (- 16 (* 8 i)))) k) 1) 256)))))
                  (list (list "startZ" "dZdX" "dZdY"
                              (if (= (isa.rdp::px-z-prim px) 1)
                                  (let ((z (ash (logand (isa.rdp::rdp-prim-z r) #x7FFF) 3)))
                                    (lambda (x y) (declare (ignore x y)) (list (ash z 10) 0 0)))
                                  (rv-scale (rv-plane px 7) 3))))
                  (when textured
                    (list (list "startS" "dSdX" "dSdY"
                                (rv-tex-scale (rv-plane px 4) wplane persp (aref (isa.rdp::rdp-t-shift-s r) tile)
                                              (+ (aref (isa.rdp::rdp-t-sl r) tile) (* 4 (getf tex :off-s)) (- half)) (getf tex :lod)))
                          (list "startT" "dTdX" "dTdY"
                                (rv-tex-scale (rv-plane px 5) wplane persp (aref (isa.rdp::rdp-t-shift-t r) tile)
                                              (+ (aref (isa.rdp::rdp-t-tl r) tile) (* 4 (getf tex :off-t)) (- half)) (getf tex :lod)))
                          (list "startW" "dWdX" "dWdY" (rv-scale wplane 2)))))))
          (dolist (tri tris)
            (let* ((vs (sort (mapcar #'rv-vertex tri) #'< :key #'second))
                   (a (first vs)) (b (second vs)) (c (third vs)))
              (unless (= 0 (- (* (- (first b) (first a)) (- (second c) (second a)))
                              (* (- (first c) (first a)) (- (second b) (second a)))))
                (rv-w "vertexAx" (first a)) (rv-w "vertexAy" (second a))
                (rv-w "vertexBx" (first b)) (rv-w "vertexBy" (second b))
                (rv-w "vertexCx" (first c)) (rv-w "vertexCy" (second c))
                (rv-params px planes (first a) (second a))
                (rv-w "triangleCMD" 0)))))
        (rv-count :mapped (format nil "~(~A~) (~(~A~))" (if copy "copy rectangle" kind) (getf plan :kind)))))))

(defun rv-window (r px tile t-axis bbox bilinear)
  "(first count): the texels (relative to SL or TL) a primitive without perspective reaches
   over BBOX on its S (T-AXIS: T) axis, one more with BILINEAR"
  (let* ((f (rv-tex-scale (rv-plane px (if t-axis 5 4)) (rv-plane px 6) nil
                          (aref (if t-axis (isa.rdp::rdp-t-shift-t r) (isa.rdp::rdp-t-shift-s r)) tile)
                          (aref (if t-axis (isa.rdp::rdp-t-tl r) (isa.rdp::rdp-t-sl r)) tile) 0))
         (vs (loop for (x y) in (list (list (first bbox) (second bbox)) (list (- (third bbox) 1) (second bbox))
                                      (list (first bbox) (- (fourth bbox) 1)) (list (- (third bbox) 1) (- (fourth bbox) 1)))
                   collect (let ((p (funcall f x y)))
                             ;; the pixel's values up to a step across and down
                             (list (ash (first p) -18) (ash (+ (first p) (second p) (third p)) -18)))))
         (lo (reduce #'min (mapcar #'first vs))) (hi (reduce #'max (mapcar #'second vs))))
    (setq lo (min lo hi) hi (max (reduce #'max (mapcar #'first vs)) hi))
    (list lo (+ (- hi lo) (if bilinear 2 1)))))

(defun rv-depth-func (px)
  "the Voodoo's depth test for the RDP's Z mode: opaque and interpenetrating pass at or in
   front of the stored depth (the depth range not modelled), transparent in front, decal at
   or in front with a bias"
  (case (isa.rdp::px-z-mode px) (2 1) (t 3)))

(defun rv-alpha-mode (px blend copy two)
  "alphaMode: the alpha compare as the alpha test (copy mode: alpha above 0; else at or
   above the blend colour's alpha), the blend's factors"
  (let ((v 0) (b (getf blend :blend)))
    (cond (copy
           (when (= (isa.rdp::px-alpha-cmp px) 1)
             (setq v (logior (vd-set-field alphaMode alpha-test 0 1) (vd-set-field alphaMode alpha-func 0 4)))))
          ((= (isa.rdp::px-alpha-cmp px) 1)
           (when two (rv-count :approx "a two-cycle alpha compare on the last cycle's alpha"))
           (setq v (logior (vd-set-field alphaMode alpha-test 0 1) (vd-set-field alphaMode alpha-func 0 6)
                           (vd-set-field alphaMode alpha-ref 0 (ldb (byte 8 0) (isa.rdp::rdp-blend *rv-rdp*))))))
          ((and (= (isa.rdp::px-antialias px) 1) (= (isa.rdp::px-alpha-cvg px) 1) (= (isa.rdp::px-cvg-x-alpha px) 1))
           (rv-count :approx "coverage times alpha as an alpha test at 32")
           (setq v (logior (vd-set-field alphaMode alpha-test 0 1) (vd-set-field alphaMode alpha-func 0 6)
                           (vd-set-field alphaMode alpha-ref 0 32)))))
    (when b
      (setq v (logior v (vd-set-field alphaMode alpha-blend 0 1) (vd-set-field alphaMode src-rgb 0 (first b))
                      (vd-set-field alphaMode dst-rgb 0 (second b)))))
    v))

(defun rv-tile-differs (rdp tile)
  "does tile TILE + 1 differ from TILE (two-cycle texel 1)?"
  (let ((n (logand (+ tile 1) 7)))
    (dolist (acc (list #'isa.rdp::rdp-t-format #'isa.rdp::rdp-t-size #'isa.rdp::rdp-t-line #'isa.rdp::rdp-t-tmem
                       #'isa.rdp::rdp-t-palette #'isa.rdp::rdp-t-mask-t #'isa.rdp::rdp-t-mask-s #'isa.rdp::rdp-t-shift-s
                       #'isa.rdp::rdp-t-shift-t #'isa.rdp::rdp-t-sl #'isa.rdp::rdp-t-tl) nil)
      (unless (= (aref (funcall acc rdp) tile) (aref (funcall acc rdp) n)) (return t)))))

;;; ---- the hook --------------------------------------------------------------------------------------------

(defun rv-install (rdp)
  "RDP's drawing to the Voodoo: its draw functions and TMEM loads wrapped (the evaluator's
   SYMBOL-FUNCTION; a lowered build would choose them by BUILD-CASE)"
  (rv-init rdp)
  (unless *rv-software*
    (setq *rv-software* (list (symbol-function 'isa.rdp::draw-fill-rect) (symbol-function 'isa.rdp::draw-triangle)
                              (symbol-function 'isa.rdp::draw-tex-rect)))
    (let ((fill (first *rv-software*)) (tri (second *rv-software*)) (tr (third *rv-software*)))
      (setf (symbol-function 'isa.rdp::draw-fill-rect)
            (lambda (r w lo hi)
              (cond ((not (eq r *rv-rdp*)) (funcall fill r w lo hi))
                    ((= (isa.rdp::px-cycle (isa.rdp::rdp-px r)) isa.rdp::+cycle-fill+) (rv-fill-rect w))
                    (t (rv-draw :rect w))))
            (symbol-function 'isa.rdp::draw-triangle)
            (lambda (r op) (if (eq r *rv-rdp*) (rv-draw :triangle op) (funcall tri r op)))
            (symbol-function 'isa.rdp::draw-tex-rect)
            (lambda (r flip) (if (eq r *rv-rdp*) (rv-draw :tex-rect flip) (funcall tr r flip)))))
    (dolist (name '(isa.rdp::tmem-load-tile isa.rdp::tmem-load-tlut isa.rdp::tmem-load-block))
      (let ((f (symbol-function name)))
        (setf (symbol-function name)
              (lambda (r w)
                (when (eq r *rv-rdp*)
                  ;; the image may be what the load reads: written back first
                  (rv-flush)
                  (incf *rv-tex-gen*))
                (funcall f r w))))))
  nil)
