;;;; shade.lisp - the abstract programmable pipeline: stages, interfaces, 4-lane values, the shading machine.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; GFX.LISP is the vocabulary of a GPU's fixed state; this file is that of
;;;; its programmable stages. A guest's shader programs (the RSX's vertex and
;;;; fragment programs, later the GameCube/Wii TEV, a fixed-function
;;;; combiner written as a program) and a host's shading language (SPIR-V)
;;;; both map to it, so ctil can match one against the other
;;;; (docs/shade.md).
;;;;
;;;; Values. A shading value is a VEC4: four IEEE single floats as a v128,
;;;; component i (x y z w) in lane i of width 32 (lane 0 most significant,
;;;; vec.lisp). That is also how src/isa/spirv models a v4f32, so a
;;;; lane-wise operation of a guest and of SPIR-V are the same VMAP:
;;;;
;;;;   (fmap (a b) (* a b) x y)     ; lane-wise, the body over floats
;;;;   ==> (vmap 32 (lambda (a b) (f32-bits (* (bits-f32 a) (bits-f32 b)))) x y)
;;;;
;;;; Swizzles (VEC4-SWIZZLE, 2 bits per component, component k of the
;;;; result from (ldb (byte 2 (* 2 k)) sel)), write masks (VEC4-MERGE, bit k
;;;; = component k), saturation (FSAT), condition codes (SHADE-COND-MASK:
;;;; which lanes of a condition register compare with 0 as asked).
;;;;
;;;; Stages and interfaces. A stage (SHADE-STAGE: vertex, fragment) reads
;;;; inputs and writes outputs through slots whose meaning is a SHADE-SLOT:
;;;; a vertex attribute, a value interpolated from the previous stage (a
;;;; varying, with an interpolation mode), the position, point size, clip
;;;; distances, the fragment's window position and facing, colour targets,
;;;; depth. It reads uniform banks (constants) and samples textures
;;;; (SHADE-DIM, projection, LOD bias or explicit LOD or gradients, shadow
;;;; compare). A guest translator records what a program uses in a
;;;; SHADE-IFACE; the host realises the declarations from it.
;;;;
;;;; The machine. SHADE is the state of one invocation of a stage, for
;;;; reference interpreters (the semantics executed in Lisp and C):
;;;; temporaries, inputs, outputs, constants, condition registers, address
;;;; registers (relative constant indexing), a program counter, a call
;;;; stack, loop counters, the kill flag. A guest ISA's instructions are
;;;; DEFINSNs over it (src/isa/rsx/vp.lisp, fp.lisp). Texture sampling and
;;;; derivatives are hooks (SHADE-SAMPLE, SHADE-DERIVATIVE) a harness
;;;; defines again.

(in-package :core)

;;; ---- enumerations: canonical codes (gfx-code reads them) -------------------------------------------

(defgfxenum shade-stage vertex fragment)

;; what an input or output slot carries
(defgfxenum shade-slot
  none
  attribute                             ; vertex input: an attribute (index = location)
  varying                               ; out of one stage, interpolated into the next (index = location)
  position                              ; vertex output: clip-space position
  point-size                            ; vertex output: x
  clip-distance                         ; vertex output: one distance (index = plane)
  frag-coord                            ; fragment input: window x y z, 1/w
  front-facing                          ; fragment input: the primitive faces the viewer
  color                                 ; fragment output: colour target (index = target)
  depth)                                ; fragment output: depth

(defgfxenum shade-interp smooth flat noperspective)

;; texture dimensionality (a 1D texture is a 2D one of height 1 on hosts that prefer it)
(defgfxenum shade-dim dim-1d dim-2d dim-3d dim-cube)

;; how a texture is sampled; projection and shadow compare are flags (SHADE-SAMPLE-...)
(defgfxenum shade-lod implicit bias explicit gradient)

(defconstant +shade-sample-project+ 1)  ; coordinates divided by w (or the last component) first
(defconstant +shade-sample-shadow+ 2)   ; a depth compare against the reference in the coordinates

;;; ---- 4-lane float values --------------------------------------------------------------------------

(deftype vec4 () '(unsigned-byte 128))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun fmap-body (params expr)
    "EXPR with each parameter read as a float"
    (sublis (mapcar (lambda (p) (cons p (list 'bits-f32 p))) params) expr)))

;; (fmap (a b ...) float-expr va vb ...): a lane-wise float operation; each
;; parameter is lane i of its vector as a float, the result is stored as
;; single float bits
(defmacro fmap (params expr &rest vectors)
  `(vmap 32 (lambda ,params (f32-bits ,(fmap-body params expr))) ,@vectors))

;; (vec4 x y z w): four floats
(defmacro vec4 (x y z w)
  `(logior (ash (f32-bits ,x) 96) (ash (f32-bits ,y) 64) (ash (f32-bits ,z) 32) (f32-bits ,w)))

;; f in every component
(defmacro vec4-splat (f) `(vsplat 32 (f32-bits ,f)))

;; component i: its bits, its float
(defmacro vec4-ref (v i) `(lane 32 ,v ,i))
(defmacro vec4-float (v i) `(bits-f32 (lane 32 ,v ,i)))

(defun vec4-swizzle (v sel)
  "component k of the result is component (ldb (byte 2 (* 2 k)) SEL) of V"
  (declare (type vec4 v) (type (unsigned-byte 8) sel))
  (vlanes 32 (k) (lane 32 v (ldb (byte 2 (* 2 k)) sel))))

(defun vec4-merge (old new mask)
  "NEW in the components whose bit is set in MASK (bit k = component k), OLD elsewhere"
  (declare (type vec4 old new) (type (unsigned-byte 4) mask))
  (vlanes 32 (k) (if (logbitp k mask) (lane 32 new k) (lane 32 old k))))

(defun vec4-dot (n a b)
  "the dot product of the first N components, summed in order x y z w, each step rounded"
  (declare (type vec4 a b) (type (unsigned-byte 3) n))
  (let ((s (* (vec4-float a 0) (vec4-float b 0))))
    (declare (type single-float s))
    (dotimes (k (- n 1) s)
      (setq s (+ s (* (bits-f32 (lane 32 a (+ k 1))) (bits-f32 (lane 32 b (+ k 1)))))))))

(defun fsat (x)
  "a float clamped to [0, 1]; a NaN becomes 0"
  (declare (type single-float x))
  (cond ((> x 1.0) 1.0) ((> x 0.0) x) (t 0.0)))

(defun f32-floor (x)
  "the float bits of floor(X) (X float bits): exact, infinities and NaNs kept, -0 kept"
  (declare (type (unsigned-byte 32) x))
  (if (>= (ldb (byte 8 23) x) 150)        ; |x| >= 2^23, an infinity or a NaN: already whole
      x
      (let ((r (f32-bits (float (floor (bits-f32 x)) 1.0))))
        (if (= (ldb (byte 31 0) r) 0) (logior r (logand x #x80000000)) r))))

(defun f32-fract (x)
  "x - floor(x), as float bits"
  (declare (type (unsigned-byte 32) x))
  (f32-bits (- (bits-f32 x) (bits-f32 (f32-floor x)))))

(defun f32-sign (x)
  "-1, 0 or 1 by the sign of X (float bits); a zero stays itself, a NaN gives 0"
  (declare (type (unsigned-byte 32) x))
  (let ((f (bits-f32 x)))
    (cond ((> f 0.0) #x3F800000) ((< f 0.0) #xBF800000) ((= f 0.0) x) (t 0))))

(defun shade-cond-mask (cc sel lt eq gt)
  "the 4-bit lane mask of the condition register CC (swizzled by SEL): lane k
   is set when its value compares with 0 as LT, EQ, GT ask (all three: always;
   none: never). A NaN is in no relation (except for always)."
  (declare (type vec4 cc) (type (unsigned-byte 8) sel) (type (unsigned-byte 1) lt eq gt))
  (let ((c (vec4-swizzle cc sel)) (m 0))
    (declare (type (unsigned-byte 4) m))
    (when (= (+ lt eq gt) 3)
      (return-from shade-cond-mask 15))
    (dotimes (k 4 m)
      (let ((f (bits-f32 (lane 32 c k))))
        (when (or (and (= lt 1) (< f 0.0)) (and (= eq 1) (= f 0.0)) (and (= gt 1) (> f 0.0)))
          (setq m (logior m (ash 1 k))))))))

;;; ---- the interface of a stage ---------------------------------------------------------------------

(defmacro shade-slots () 32)            ; input and output slots per stage
(defmacro shade-samplers () 20)         ; texture units a stage may sample

(defstruct (shade-iface (:conc-name sif-))
  (stage 0 :type u8)
  ;; slot i: what it carries (a shade-slot code), its index, interpolation
  (in-kind (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (32)))
  (in-index (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (32)))
  (in-interp (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (32)))
  (in-used 0 :type u32)                 ; bit i: slot i is read
  (out-kind (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (32)))
  (out-index (make-array 32 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (32)))
  (out-used 0 :type u32)                ; bit i: slot i is written
  ;; uniform banks: vec4 counts (bank 0 the program's constants, bank 1 parameters)
  (bank-size (make-array 2 :element-type '(unsigned-byte 16) :initial-element 0)
   :type (simple-array (unsigned-byte 16) (2)))
  ;; texture units: dimensionality (shade-dim), flags (+shade-sample-...+ ever used)
  (sampler-used 0 :type u32)
  (sampler-dim (make-array 20 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (20)))
  (sampler-flags (make-array 20 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (20)))
  ;; what the program does: discards, exports depth, uses derivatives
  (kills 0 :type u1)
  (derivatives 0 :type u1))

(defun shade-iface-reset (f stage)
  "make F the empty interface of STAGE (a shade-stage code)"
  (declare (type shade-iface f) (type u8 stage))
  (setf (sif-stage f) stage (sif-in-used f) 0 (sif-out-used f) 0 (sif-sampler-used f) 0
        (sif-kills f) 0 (sif-derivatives f) 0)
  (dotimes (i 32)
    (setf (aref (sif-in-kind f) i) 0 (aref (sif-in-index f) i) 0 (aref (sif-in-interp f) i) 0
          (aref (sif-out-kind f) i) 0 (aref (sif-out-index f) i) 0))
  (dotimes (i 2) (setf (aref (sif-bank-size f) i) 0))
  (dotimes (i 20) (setf (aref (sif-sampler-dim f) i) 0 (aref (sif-sampler-flags f) i) 0))
  nil)

(defun shade-iface-input (f slot kind index interp)
  "slot SLOT of F's inputs carries KIND (shade-slot) INDEX, interpolated as INTERP"
  (declare (type shade-iface f) (type u8 slot kind index interp))
  (setf (aref (sif-in-kind f) slot) kind (aref (sif-in-index f) slot) index
        (aref (sif-in-interp f) slot) interp)
  nil)

(defun shade-iface-output (f slot kind index)
  "slot SLOT of F's outputs carries KIND (shade-slot) INDEX"
  (declare (type shade-iface f) (type u8 slot kind index))
  (setf (aref (sif-out-kind f) slot) kind (aref (sif-out-index f) slot) index)
  nil)

;;; ---- the shading machine (reference interpretation) -----------------------------------------------

(defmacro shade-temps () 64)
(defmacro shade-consts () 512)
(defmacro shade-stack () 16)

;; registers are vec4s stored as 4 u32 words, component x first
(defstruct (shade (:conc-name sh-))
  (temp (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (in (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (out (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (128)))
  (const (make-array 2048 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (2048)))
  (cc (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (addr (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0) ; s32 lanes
   :type (simple-array (unsigned-byte 32) (8)))
  ;; control
  (pc 0 :type u32)
  (next 0 :type u32)                    ; the instruction after this one (set by the runner)
  (stack (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (16)))
  (sp 0 :type u8)
  (loop-count (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (loop-index (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) ; s32
   :type (simple-array (unsigned-byte 32) (4)))
  (loop-step (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)  ; s32
   :type (simple-array (unsigned-byte 32) (4)))
  (loop-start (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (loop-end (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (4)))
  (loops 0 :type u8)                    ; loop depth
  ;; structured ifs: where the taken branch's code ends (else) and the construct ends
  (if-else (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (if-end (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (8)))
  (ifs 0 :type u8)
  (base 0 :type u32)                    ; where the program is (a guest address), for programs in memory
  (branch-bits 0 :type u32)             ; static branch booleans (the RSX's transform branch bits)
  (facing 1 :type u1)                   ; fragment: 1 front-facing
  (killed 0 :type u1)
  (done 0 :type u1)
  (steps 0 :type u32))

(defmacro define-shade-bank (name slot)
  (let ((get (intern (format nil "SHADE-~A" name) :core))
        (set (intern (format nil "SHADE-SET-~A" name) :core)))
    `(progn
       (defun ,get (sh i)
         ,(format nil "~(~A~) register I as a vec4" name)
         (declare (type shade sh) (type u32 i))
         (let ((a (,slot sh)) (b (* 4 i)))
           (logior (ash (aref a b) 96) (ash (aref a (+ b 1)) 64) (ash (aref a (+ b 2)) 32) (aref a (+ b 3)))))
       (defun ,set (sh i v)
         ,(format nil "~(~A~) register I := V" name)
         (declare (type shade sh) (type u32 i) (type vec4 v))
         (let ((a (,slot sh)) (b (* 4 i)))
           (setf (aref a b) (lane 32 v 0) (aref a (+ b 1)) (lane 32 v 1)
                 (aref a (+ b 2)) (lane 32 v 2) (aref a (+ b 3)) (lane 32 v 3)))
         nil))))

(define-shade-bank temp sh-temp)
(define-shade-bank in sh-in)
(define-shade-bank out sh-out)
(define-shade-bank const sh-const)
(define-shade-bank cc sh-cc)
(define-shade-bank addr sh-addr)

(defun shade-reset (sh)
  "a fresh invocation: every register 0, outputs (0 0 0 1), control at slot 0"
  (declare (type shade sh))
  (dotimes (i 256) (setf (aref (sh-temp sh) i) 0))
  (dotimes (i 16) (shade-set-out sh i (vec4 0.0 0.0 0.0 1.0)))
  (dotimes (i 8) (setf (aref (sh-cc sh) i) 0 (aref (sh-addr sh) i) 0))
  (setf (sh-pc sh) 0 (sh-next sh) 0 (sh-sp sh) 0 (sh-loops sh) 0 (sh-ifs sh) 0 (sh-killed sh) 0 (sh-done sh) 0
        (sh-steps sh) 0)
  nil)

;;; Hooks: a harness that has textures or neighbouring fragments defines
;;; them again.
(declaim (notinline shade-sample shade-derivative))

(defun shade-sample (sh unit dim coords lod-kind lod dx dy flags)
  "texture UNIT (of dimensionality DIM, a shade-dim code) sampled at COORDS
   (a vec4) with LOD-KIND (shade-lod) and LOD (a float: bias or level) or
   the gradients DX DY (vec4s), FLAGS +shade-sample-...+ -> a vec4. Here: (0 0 0 0)."
  (declare (type shade sh) (type u8 unit dim lod-kind flags) (type vec4 coords dx dy) (type single-float lod)
           (ignorable sh unit dim coords lod-kind lod dx dy flags))
  0)

(defun shade-derivative (sh v axis)
  "the screen-space derivative of V along AXIS (0 x, 1 y) -> a vec4. One
   invocation alone has no neighbours: here 0."
  (declare (type shade sh) (type vec4 v) (type u1 axis) (ignorable sh v axis))
  0)

;; the accessors of the two structs are vocabulary too
(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(sif-stage sif-in-kind sif-in-index sif-in-interp sif-in-used sif-out-kind sif-out-index
            sif-out-used sif-bank-size sif-sampler-used sif-sampler-dim sif-sampler-flags sif-kills
            sif-derivatives
            sh-temp sh-in sh-out sh-const sh-cc sh-addr sh-pc sh-next sh-stack sh-sp sh-loop-count
            sh-loop-index sh-loop-step sh-loop-start sh-loop-end sh-loops sh-if-else sh-if-end sh-ifs sh-base
            sh-branch-bits sh-facing
            sh-killed sh-done sh-steps)
          :core))

;;; ---- packing: four or two components in one 32-bit word, component x lowest -----------------
;;; As GLSL.std.450's Pack/Unpack instructions define them [GLSL450]; sRGB [SRGB].

(defun f32-round-even (x)
  "the float X rounded to the nearest whole number, ties to even, as an integer (|X| < 2^31)"
  (declare (type single-float x))
  (round x))

(defun shade-pack-unorm8 (v)
  "GLSL packUnorm4x8: round(clamp(c, 0, 1) * 255) per component, x in bits 0..7"
  (declare (type vec4 v))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (k 4 r)
      (setq r (logior r (ash (f32-round-even (* (fsat (vec4-float v k)) 255.0)) (* 8 k)))))))

(defun shade-pack-snorm8 (v)
  "GLSL packSnorm4x8: round(clamp(c, -1, 1) * 127) per component, two's complement bytes"
  (declare (type vec4 v))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (k 4 r)
      (let ((c (min (max (vec4-float v k) -1.0) 1.0)))
        (setq r (logior r (ash (wrap 8 (f32-round-even (* (if (= c c) c 0.0) 127.0))) (* 8 k))))))))

(defun shade-pack-unorm16 (v)
  "GLSL packUnorm2x16 of x and y"
  (declare (type vec4 v))
  (logior (f32-round-even (* (fsat (vec4-float v 0)) 65535.0))
          (ash (f32-round-even (* (fsat (vec4-float v 1)) 65535.0)) 16)))

(defun shade-pack-half (v)
  "GLSL packHalf2x16 of x and y"
  (declare (type vec4 v))
  (logior (f16-bits (vec4-ref v 0)) (ash (f16-bits (vec4-ref v 1)) 16)))

(defun shade-unpack-unorm8 (u)
  (declare (type u32 u))
  (vec4 (/ (float (ldb (byte 8 0) u) 1.0) 255.0) (/ (float (ldb (byte 8 8) u) 1.0) 255.0)
        (/ (float (ldb (byte 8 16) u) 1.0) 255.0) (/ (float (ldb (byte 8 24) u) 1.0) 255.0)))

(defun shade-unpack-snorm8 (u)
  (declare (type u32 u))
  (vlanes 32 (k) (f32-bits (max -1.0 (/ (float (sext 8 (ldb (byte 8 (* 8 k)) u)) 1.0) 127.0)))))

(defun shade-unpack-unorm16 (u)
  "x y x y"
  (declare (type u32 u))
  (let ((x (/ (float (ldb (byte 16 0) u) 1.0) 65535.0)) (y (/ (float (ldb (byte 16 16) u) 1.0) 65535.0)))
    (vec4 x y x y)))

(defun shade-unpack-half (u)
  "x y x y"
  (declare (type u32 u))
  (let ((x (bits16-f32 (ldb (byte 16 0) u))) (y (bits16-f32 (ldb (byte 16 16) u))))
    (logior (ash x 96) (ash y 64) (ash x 32) y)))

(defun shade-srgb-encode (c)
  "linear to sRGB of one component in [0, 1]"
  (declare (type single-float c))
  (let ((c (fsat c)))
    (if (<= c 0.0031308) (* c 12.92) (- (* 1.055 (expt c (/ 1.0 2.4))) 0.055))))

(defun shade-srgb-decode (c)
  "sRGB to linear of one component"
  (declare (type single-float c))
  (if (<= c 0.04045) (/ c 12.92) (expt (/ (+ c 0.055) 1.055) 2.4)))
