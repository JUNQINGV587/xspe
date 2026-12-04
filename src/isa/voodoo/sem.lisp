;;;; sem.lisp - the Voodoo's instructions: what each register write means.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An instruction of the Voodoo is a write of one of its registers ([SST1] 5). DEFVD states
;;;; one: its meaning on the abstract graphics state (src/core/gfx.lisp, GS forms on GFX), the
;;;; reference's own state (VD, the value V, the chip field CHIP), and its cost class
;;;; (cost.lisp):
;;;;
;;;;   (defvd fbzMode (:cost :state)
;;;;     (setf (gs depth test) (vd-field fbzMode depth v) ...))
;;;;
;;;; DEFVD records the body and the (group field) pairs it writes (GFX-COLLECT-WRITES), as DEFVK
;;;; does for Vulkan; the plans (plan.lisp) and the pairs read them. Commands call a gfx op
;;;; (gfx-draw, gfx-clear, gfx-flip) and the reference's (VD-TRIANGLE, VD-FASTFILL). VD-WRITE is
;;;; the decoder: a byte address of the register space ([SST1] 4, 5: chip 13:10, register 9:2)
;;;; to the instruction of the build's model's register there; a register without a DEFVD is
;;;; stored only.

(in-package :isa.voodoo)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *vd-sems* nil "((register cost body writes) ...) in definition order")
  (defun vd-sem (register) (find (string register) *vd-sems* :key (lambda (e) (string (car e))) :test #'string-equal))
  (defun vd-commands () (mapcar #'car *vd-sems*))
  (defun vd-sem-body (register) (third (vd-sem register)))
  (defun vd-writes (register) (fourth (vd-sem register)))
  (defun vd-sem-fn (register) (intern (format nil "VD-SEM-~:@(~A~)" register) :isa.voodoo)))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *vd-helpers* nil "((name . body) ...): the DEFVDFUNs, whose writes count as their callers'")
  (defun vd-expand-helpers (body)
    "BODY with each call of a DEFVDFUN replaced by that function's body (for the record only)"
    (cond ((atom body) body)
          ((and (symbolp (car body)) (assoc (car body) *vd-helpers*))
           (cons 'progn (vd-expand-helpers (cdr (assoc (car body) *vd-helpers*)))))
          ((eq (car body) 'vd-set-stage) (vd-expand-helpers (macroexpand-1 body)))
          (t (cons (vd-expand-helpers (car body)) (vd-expand-helpers (cdr body)))))))

(defmacro defvdfun (name params &body body)
  "a DEFUN whose abstract-state writes count as those of the DEFVDs that call it"
  `(progn
     (eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *vd-helpers* (cons (cons ',name ',body) (remove ',name *vd-helpers* :key #'car))))
     (defun ,name ,params ,@body)))

(defmacro defvd (register &rest options-and-body)
  (let ((cost :state) (body options-and-body))
    (loop while (and (consp (car body)) (keywordp (caar body)))
          do (let ((o (pop body))) (ecase (car o) (:cost (setq cost (cadr o))))))
    `(progn
       (eval-when (:compile-toplevel :load-toplevel :execute)
         (setq *vd-sems* (append (remove ',register *vd-sems* :key #'car)
                                 (list (list ',register ,cost ',body ',(gfx-collect-writes (vd-expand-helpers body)))))))
       (defun ,(vd-sem-fn register) (vd v chip)
         (declare (type vd vd) (type u32 v) (type u8 chip) (ignorable chip))
         (let ((gfx (vd-gfx vd)))
           (declare (ignorable gfx))
           ,@body)
         nil))))

(defmacro vd-store (name) `(setf (vd-r vd ,name) v))

(defun vd-tmu-selected (chip tmu)
  "does the chip field CHIP select TMU? (0: every chip; bit 1 TREX0, bit 2 TREX1: [SST1] 5)"
  (declare (type u8 chip tmu))
  (or (= chip 0) (logbitp (+ tmu 1) chip)))

;;; ---- the iterated parameters ([SST1] 5.3 - 5.14) ------------------------------------------
;;; the integer registers at #x008 - #x07C, the float ones at #x088 - #x0FC (each its integer
;;; register's address + #x80, [SST1] 5's table). S, T and W go to the TMUs the chip field
;;; selects (and W to the FBI too).

(defun vd-float-fixed (v bits)
  "the float of bits V times 2^BITS, truncated ([SST1] 5.15: the floats are converted to the
   integer registers' fixed point)"
  (declare (type u32 v) (type u8 bits))
  (let ((f (bits-f32 v)))
    (if (or (/= f f) (> (abs f) 1.0e18)) 0 (truncate (* f (case bits (4 16.0) (12 4096.0) (t 4294967296.0)))))))

(defun vd-param-write (vd j k v chip float)
  "register J (0 R, 1 G, 2 B, 3 Z, 4 A, 5 S, 6 T, 7 W: [SST1] 5's order) of the starts (K 0),
   d/dx (1) or d/dy (2), from the register value V"
  (declare (type vd vd) (type u8 j k chip) (type u32 v))
  (macrolet ((val (bits int) `(if float (vd-float-fixed v ,bits) ,int)))
    (cond ((<= j +vd-a+)
           (let ((p j))                ; colours and alpha 12.12 (24 bits), Z 20.12 (32)
             (setf (vd-p vd p k) (val 12 (if (= p +vd-z+) (sext 32 v) (sext 24 (ldb (byte 24 0) v)))))))
          ((= j 7)                      ; W: 2.30
           (let ((w (val 32 (ash (sext 32 v) 2))))
             (when (or (= chip 0) (logbitp 0 chip)) (setf (vd-p vd +vd-w+ k) w))
             (dotimes (i +vd-tmus+) (when (vd-tmu-selected chip i) (setf (vd-p vd (+ +vd-w0+ (* 3 i)) k) w)))))
          (t                            ; S, T: 14.18
           (let ((x (val 32 (ash (sext 32 v) 14))))
             (dotimes (i +vd-tmus+)
               (when (vd-tmu-selected chip i) (setf (vd-p vd (+ (- j 5) (* 3 i) +vd-s0+) k) x))))))))

(defun vd-vertex-write (vd i v float)
  "vertex coordinate I (0 Ax, 1 Ay ... 5 Cy) in 12.4 ([SST1] 5.3)"
  (declare (type vd vd) (type u8 i) (type u32 v))
  (setf (aref (vd-vtx vd) i) (if float (vd-float-fixed v 4) (sext 16 (ldb (byte 16 0) v)))))

;;; ---- the triangle: its meaning on the abstract state ----------------------------------------
;;; Three immediate vertices in 12.4 (xy-fraction 4), each one's colour, depth and S, T, Q the
;;; plane of the start and gradients at that vertex; the rules VOODOO. The reference draws it
;;; from the start and gradients themselves (raster.lisp).

(defun vd-plane-at (vd p x y)
  "parameter P at the 12.4 point (X, Y): the start (at vertex A) moved by the gradients"
  (declare (type vd vd) (type u8 p) (type s32 x y))
  (let ((ax (aref (vd-vtx vd) 0)) (ay (aref (vd-vtx vd) 1)))
    (vd-s64 (+ (vd-p vd p 0) (ash (+ (vd-s64 (* (- x ax) (vd-p vd p 1))) (vd-s64 (* (- y ay) (vd-p vd p 2)))) -4)))))

(defvdfun vd-gfx-triangle (vd gfx)
  (declare (type vd vd) (type gfx gfx))
  (setf (gs primitive topology) (gfx-code topology triangle-list) (gs immediate count) 3
        (gs coordinates xy-fraction) 4 (gs coordinates offset-x) 0 (gs coordinates offset-y) 0
        (gs raster rules) (gfx-code raster-rules voodoo))
  (dotimes (i 3)
    (let ((x (aref (vd-vtx vd) (* 2 i))) (y (aref (vd-vtx vd) (+ (* 2 i) 1))))
      (macrolet ((c8 (p) `(vd-clamp (ash (vd-plane-at vd ,p x y) -12) 0 255)))
        (setf (gs immediate i x) x (gs immediate i y) y
              (gs immediate i z) (vd-clamp (ash (vd-plane-at vd +vd-z+ x y) -12) 0 #xFFFF)
              (gs immediate i color) (logior (c8 +vd-r+) (ash (c8 +vd-g+) 8) (ash (c8 +vd-b+) 16) (ash (c8 +vd-a+) 24))
              (gs immediate i s) (* (vd-plane-at vd +vd-s0+ x y) (/ 1.0 4294967296.0))
              (gs immediate i tt) (* (vd-plane-at vd +vd-t0+ x y) (/ 1.0 4294967296.0))
              (gs immediate i q) (* (vd-plane-at vd +vd-w0+ x y) (/ 1.0 4294967296.0)))))))

(defvd triangleCMD (:cost :draw)
  (vd-gfx-triangle vd gfx)
  (gfx-draw gfx (gfx-code draw-kind direct) 3 1 0 0 0)
  (vd-triangle vd))

(defvd ftriangleCMD (:cost :draw)
  (vd-gfx-triangle vd gfx)
  (gfx-draw gfx (gfx-code draw-kind direct) 3 1 0 0 0)
  (vd-triangle vd))

;;; ---- the pixel pipeline's state --------------------------------------------------------------

(defun vd-blend-code (k src)
  "alphaMode's blend factor K as a canonical blend-factor ([SST1] 5.18's table): A_COLOR is
   the other side's colour; 15 ASATURATE (source) or A_COLORBEFOREFOG (destination)"
  (declare (type u8 k))
  (case k
    (0 (gfx-code blend-factor zero)) (1 (gfx-code blend-factor src-alpha))
    (2 (if src (gfx-code blend-factor dst-color) (gfx-code blend-factor src-color)))
    (3 (gfx-code blend-factor dst-alpha)) (4 (gfx-code blend-factor one))
    (5 (gfx-code blend-factor one-minus-src-alpha))
    (6 (if src (gfx-code blend-factor one-minus-dst-color) (gfx-code blend-factor one-minus-src-color)))
    (7 (gfx-code blend-factor one-minus-dst-alpha))
    (t (if src (gfx-code blend-factor src-alpha-saturate) (gfx-code blend-factor color-before-fog)))))

(defvd fbzMode
  (vd-store "fbzMode")
  (setf (gs depth test) (vd-field fbzMode depth v) (gs depth write) (vd-field fbzMode aux-write v)
        (gs depth compare) (vd-field fbzMode depth-func v)
        (gs depth kind) (if (= (vd-field fbzMode wbuffer v) 1) (gfx-code depth-kind w-float) (gfx-code depth-kind z))
        (gs depth source-constant) (vd-field fbzMode depth-source v)
        (gs depth-bias enable) (vd-field fbzMode depth-bias v)
        (gs raster dither) (vd-field fbzMode dither v) (gs raster dither-rule) (gfx-code dither-rule ordered)
        (gs raster dither-size) (if (= (vd-field fbzMode dither-2x2 v) 1) 2 4)
        (gs blend 0 write-mask) (if (= (vd-field fbzMode rgb-write v) 1) 7 0)
        (gs chroma-key enable) (vd-field fbzMode chroma v)
        (gs stipple mode) (if (= (vd-field fbzMode stipple v) 0) (gfx-code stipple-mode none)
                              (if (= (vd-field fbzMode stipple-pattern v) 1) (gfx-code stipple-mode pattern)
                                  (gfx-code stipple-mode rotate)))
        (gs coordinates origin-bottom) (vd-field fbzMode y-origin v)
        (gs scissor count) (vd-field fbzMode clip v)))

(defvd alphaMode
  (vd-store "alphaMode")
  (setf (gs alpha-test enable) (vd-field alphaMode alpha-test v)
        (gs alpha-test compare) (vd-field alphaMode alpha-func v)
        (gs alpha-test reference) (* (vd-field alphaMode alpha-ref v) (/ 1.0 255.0))
        (gs blend count) 1
        (gs blend 0 enable) (vd-field alphaMode alpha-blend v)
        (gs blend 0 src-color) (vd-blend-code (vd-field alphaMode src-rgb v) t)
        (gs blend 0 dst-color) (vd-blend-code (vd-field alphaMode dst-rgb v) nil)
        (gs blend 0 color-op) (gfx-code blend-op add)
        (gs blend 0 src-alpha) (vd-blend-code (vd-field alphaMode src-alpha v) t)
        (gs blend 0 dst-alpha) (vd-blend-code (vd-field alphaMode dst-alpha v) nil)
        (gs blend 0 alpha-op) (gfx-code blend-op add)))

(defvd fogMode
  (vd-store "fogMode")
  (setf (gs fog enable) (vd-field fogMode enable v)
        (gs fog source) (cond ((= (vd-field fogMode fogz v) 1) (gfx-code fog-source iterated-depth))
                              ((= (vd-field fogMode fogalpha v) 1) (gfx-code fog-source iterated-alpha))
                              (t (gfx-code fog-source table)))
        (gs fog add-zero) (vd-field fogMode fogadd v) (gs fog mult-zero) (vd-field fogMode fogmult v)
        (gs fog constant) (vd-field fogMode fogconstant v)))

(defvd fogColor
  (vd-store "fogColor")
  (setf (gs fog r) (ldb (byte 8 16) v) (gs fog g) (ldb (byte 8 8) v) (gs fog b) (ldb (byte 8 0) v)))

(defvd zaColor
  (vd-store "zaColor")
  (setf (gs depth constant) (ldb (byte 16 0) v) (gs depth-bias constant) (float (sext 16 (ldb (byte 16 0) v)))))

(defvd chromaKey
  (vd-store "chromaKey")
  (setf (gs chroma-key r) (ldb (byte 8 16) v) (gs chroma-key g) (ldb (byte 8 8) v) (gs chroma-key b) (ldb (byte 8 0) v)))

(defvd stipple
  (vd-store "stipple")
  (setf (gs stipple pattern) v))

;; the clip rectangle ([SST1] 5.21): left 25:16 inclusive, right 9:0 exclusive; low Y and high
;; Y. The Voodoo2's edges are 12 bits ([V2SPEC]: 27:16 and 11:0)
(defvd clipLeftRight
  (vd-store "clipLeftRight")
  (setf (gs scissor 0 x) (ldb (byte +vd-clip-bits+ 16) v)
        (gs scissor 0 width) (max 0 (- (ldb (byte +vd-clip-bits+ 0) v) (ldb (byte +vd-clip-bits+ 16) v)))))
(defvd clipLowYHighY
  (vd-store "clipLowYHighY")
  (setf (gs scissor 0 y) (ldb (byte +vd-clip-bits+ 16) v)
        (gs scissor 0 height) (max 0 (- (ldb (byte +vd-clip-bits+ 0) v) (ldb (byte +vd-clip-bits+ 16) v)))))

;;; fbzColorPath: the colour and alpha combine units as the last stage ([SST1] 5.16)
(defmacro vd-source (sel kind)
  "the combine-source of a select field SEL of KIND :other-rgb (iterated, TREX, color1),
   :other-a (the same alphas), :local-rgb (iterated, color0), :local-a (iterated A, color0's
   A, iterated Z, the Voodoo2's W)"
  (ecase kind
    (:other-rgb `(case ,sel (0 (gfx-code combine-source shade)) (1 (gfx-code combine-source previous))
                   (t (gfx-code combine-source constant1))))
    (:other-a `(case ,sel (0 (gfx-code combine-source shade-alpha)) (1 (gfx-code combine-source previous-alpha))
                 (t (gfx-code combine-source constant1-alpha))))
    (:local-rgb `(if (= ,sel 0) (gfx-code combine-source shade) (gfx-code combine-source constant0)))
    (:local-a `(case ,sel (0 (gfx-code combine-source shade-alpha)) (1 (gfx-code combine-source constant0-alpha))
                 (2 (gfx-code combine-source depth)) (t (gfx-code combine-source w))))))

(defmacro vd-set-stage (i other local aother alocal tex texa cc ca)
  "stage I of the units with packed controls CC (colour) and CA (alpha), of the sources OTHER
   LOCAL A-OTHER A-LOCAL and the factor sources TEX TEXA (mselect 4 and 5)"
  `(let ((zero (gfx-code combine-source zero)))
     (macrolet ((factor (m c-local a-other a-local f4 f5)
                  `(case ,m (0 zero) (1 ,c-local) (2 ,a-other) (3 ,a-local) (4 ,f4) (t ,f5)))
                (add (a c-local a-local) `(case ,a (1 ,c-local) (2 ,a-local) (t zero))))
       (setf (gs stage ,i color-a) (if (= (ldb (byte 1 0) ,cc) 1) zero ,other)
             (gs stage ,i color-b) (if (= (ldb (byte 1 1) ,cc) 1) ,local zero)
             (gs stage ,i color-c) (factor (ldb (byte 3 2) ,cc) ,local ,aother ,alocal ,texa ,tex)
             (gs stage ,i color-c-complement) (- 1 (ldb (byte 1 5) ,cc))
             (gs stage ,i color-d) (add (ldb (byte 2 6) ,cc) ,local ,alocal)
             (gs stage ,i color-invert) (ldb (byte 1 8) ,cc)
             (gs stage ,i alpha-a) (if (= (ldb (byte 1 0) ,ca) 1) zero ,aother)
             (gs stage ,i alpha-b) (if (= (ldb (byte 1 1) ,ca) 1) ,alocal zero)
             (gs stage ,i alpha-c) (factor (ldb (byte 3 2) ,ca) ,alocal ,aother ,alocal ,texa ,texa)
             (gs stage ,i alpha-c-complement) (- 1 (ldb (byte 1 5) ,ca))
             (gs stage ,i alpha-d) (add (ldb (byte 2 6) ,ca) ,alocal ,alocal)
             (gs stage ,i alpha-invert) (ldb (byte 1 8) ,ca)))))

(defvdfun vd-stages-gfx (vd gfx)
  "the stages of the abstract state from fbzColorPath and the TMUs' textureMode: TMU1's, TMU0's
   (when texturing), then the colour path's"
  (declare (type vd vd) (type gfx gfx))
  (let* ((fcp (vd-r vd "fbzColorPath")) (n 0) (tex (= (vd-field fbzColorPath texture-enable fcp) 1)))
    (when tex
      (loop for tmu from (- +vd-tmus+ 1) downto 0
            do (let ((tm (vd-t vd tmu "textureMode"))
                     (texel (if (= tmu 0) (gfx-code combine-source texel0) (gfx-code combine-source texel1)))
                     (texela (if (= tmu 0) (gfx-code combine-source texel0-alpha) (gfx-code combine-source texel1-alpha)))
                     (prev (if (= n 0) (gfx-code combine-source zero) (gfx-code combine-source previous)))
                     (preva (if (= n 0) (gfx-code combine-source zero) (gfx-code combine-source previous-alpha))))
                 (vd-set-stage n prev texel preva texela (gfx-code combine-source lod-fraction)
                               (gfx-code combine-source lod) (vd-tc-color tm) (vd-tc-alpha tm))
                 (incf n))))
    (let ((other (vd-source (vd-field fbzColorPath rgbselect fcp) :other-rgb))
          (aother (vd-source (vd-field fbzColorPath aselect fcp) :other-a))
          (local (vd-source (vd-field fbzColorPath cc-localselect fcp) :local-rgb))
          (alocal (vd-source (vd-field fbzColorPath cca-localselect fcp) :local-a)))
      (vd-set-stage n other local aother alocal (gfx-code combine-source previous)
                    (gfx-code combine-source previous-alpha) (vd-cc-color fcp) (vd-cc-alpha fcp)))
    (setf (gs stage count) (+ n 1))))

(defvd fbzColorPath
  (vd-store "fbzColorPath")
  (vd-stages-gfx vd gfx))

;;; ---- the TMUs ([SST1] 5.50 - 5.53) ----------------------------------------------------------

(defvdfun vd-texture-gfx (vd gfx tmu)
  "texture unit TMU of the abstract state from its registers"
  (declare (type vd vd) (type gfx gfx) (type u8 tmu))
  (let* ((tm (vd-t vd tmu "textureMode")) (tl (vd-t vd tmu "tLOD"))
         (lod (min 8 (ash (vd-field tLOD lodmin tl) -2))) (aspect (vd-field tLOD lod-aspect tl))
         (wider (= (vd-field tLOD lod-s-is-wider tl) 1))
         (w (ash (if wider 256 (ash 256 (- aspect))) (- lod))) (h (ash (if wider (ash 256 (- aspect)) 256) (- lod))))
    (setf (gs texture tmu enable) 1 (gs texture tmu kind) (gfx-code texture-kind d2)
          (gs texture tmu format) (+ +vd-format-base+ (vd-field textureMode tformat tm))
          (gs texture tmu address) (+ (* tmu +vd-tex-bytes+) (vd-lod-offset vd tmu lod))
          (gs texture tmu layout) (gfx-code texture-layout linear)
          (gs texture tmu width) (max w 1) (gs texture tmu height) (max h 1)
          (gs texture tmu pitch) (* (max w 1) (vd-tex-bpp (vd-field textureMode tformat tm)))
          (gs texture tmu levels) (+ 1 (- (min 8 (ash (vd-field tLOD lodmax tl) -2)) lod))
          (gs sampler tmu address-u) (if (= (vd-field textureMode tclamps tm) 1) (gfx-code address-mode clamp-to-edge)
                                         (gfx-code address-mode repeat))
          (gs sampler tmu address-v) (if (= (vd-field textureMode tclampt tm) 1) (gfx-code address-mode clamp-to-edge)
                                         (gfx-code address-mode repeat))
          (gs coordinates perspective) (vd-field textureMode tpersp-st tm))))

(defmacro defvd-tmu (register)
  `(defvd ,register
     (dotimes (i +vd-tmus+)
       (when (vd-tmu-selected chip i)
         (setf (vd-t vd i ,(string register)) v)
         (vd-texture-gfx vd gfx i)))
     (vd-stages-gfx vd gfx)))
(defvd-tmu textureMode)
(defvd-tmu tLOD)
(defvd-tmu texBaseAddr)
(defvd-tmu tDetail)

;;; ---- commands --------------------------------------------------------------------------------

(defvd fastfillCMD (:cost :fill)
  (let* ((fbz (vd-r vd "fbzMode")) (c1 (vd-r vd "color1")) (lr (vd-r vd "clipLeftRight")) (ly (vd-r vd "clipLowYHighY")))
    (gfx-clear gfx (logior (vd-field fbzMode rgb-write fbz) (ash (vd-field fbzMode aux-write fbz) 1)) 0
               (* (ldb (byte 8 16) c1) (/ 1.0 255.0)) (* (ldb (byte 8 8) c1) (/ 1.0 255.0))
               (* (ldb (byte 8 0) c1) (/ 1.0 255.0)) (* (ldb (byte 8 24) c1) (/ 1.0 255.0))
               (* (ldb (byte 16 0) (vd-r vd "zaColor")) (/ 1.0 65535.0)) 0
               (ldb (byte 10 16) lr) (ldb (byte 10 16) ly)
               (max 0 (- (ldb (byte 10 0) lr) (ldb (byte 10 16) lr))) (max 0 (- (ldb (byte 10 0) ly) (ldb (byte 10 16) ly))))
    (vd-fastfill vd)))

(defvd swapbufferCMD (:cost :swap)
  (setf (vd-front vd) (logxor 1 (vd-front vd)) (vd-swaps vd) (wrap 32 (+ (vd-swaps vd) 1)))
  (let ((dims (vd-r vd "videoDimensions")))
    (gfx-flip gfx (vd-front vd) (* 2 (vd-buffer-base vd (vd-front vd)))
              (+ 1 (ldb (byte 10 0) dims)) (ldb (byte 10 16) dims) (* 2 (vd-row-pixels vd)) #x1400A)))

(defvd nopCMD (:cost :state)
  (when (= (vd-field nopCMD clear-counters v) 1)
    (setf (vd-pixels-in vd) 0 (vd-chroma-fail vd) 0 (vd-zfunc-fail vd) 0 (vd-afunc-fail vd) 0 (vd-pixels-out vd) 0)))


;;; ---- the decoder -----------------------------------------------------------------------------

(defmacro define-vd-write ()
  (let* ((rows (vd-registers (vd-build-table)))
         (clauses nil))
    (dolist (r rows)
      (let ((name (first r)) (first (ash (second r) -2)) (last (ash (third r) -2)))
        (cond
          ((vd-sem name)
           (push `(,(if (= first last) first (loop for i from first to last collect i))
                   (,(vd-sem-fn name) vd data chip))
                 clauses)))))
    `(defun vd-write (vd addr data)
       "a 32-bit write of the register space at byte ADDR: the instruction of its register"
       (declare (type vd vd) (type u32 addr data))
       (let ((chip (ldb (byte 4 10) addr)) (idx (ldb (byte 8 2) addr)))
         (when (and (= (vd-field fbiInit3 remap (vd-r vd "fbiInit3")) 1) (logbitp 21 addr))
           (vd-refuse vd remap))
         (cond
           ;; vertices, starts and gradients: integer then float forms
           ((and (>= idx 2) (<= idx 7)) (vd-vertex-write vd (- idx 2) data nil))
           ((and (>= idx 8) (<= idx 31)) (vd-param-write vd (logand (- idx 8) 7) (floor (- idx 8) 8) data chip nil))
           ((and (>= idx 34) (<= idx 39)) (vd-vertex-write vd (- idx 34) data t))
           ((and (>= idx 40) (<= idx 63)) (vd-param-write vd (logand (- idx 40) 7) (floor (- idx 40) 8) data chip t))
           ((and (>= idx ,(vd-reg-index "fogTable")) (< idx ,(+ (vd-reg-index "fogTable") 32)))
            (let ((n (* 2 (- idx ,(vd-reg-index "fogTable")))))
              (setf (aref (vd-fogtab vd) n) (logior (ash (ldb (byte 8 8) data) 8) (ldb (byte 8 0) data))
                    (aref (vd-fogtab vd) (+ n 1)) (logior (ash (ldb (byte 8 24) data) 8) (ldb (byte 8 16) data)))
              (setf (gfx-ref (vd-gfx vd) fog-table n value) (ldb (byte 8 8) data)
                    (gfx-ref (vd-gfx vd) fog-table n delta) (ldb (byte 8 0) data)
                    (gfx-ref (vd-gfx vd) fog-table (+ n 1) value) (ldb (byte 8 24) data)
                    (gfx-ref (vd-gfx vd) fog-table (+ n 1) delta) (ldb (byte 8 16) data))))
           (t
            (when (or (= chip 0) (logbitp 0 chip)) (setf (aref (vd-reg vd) idx) data))
            (case idx
              ,@(reverse clauses)
              (t nil))))
         nil))))
(define-vd-write)
