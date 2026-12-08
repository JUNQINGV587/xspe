;;;; amdspv.lisp - AMD's shader ISAs -> SPIR-V: each opcode's generated semantics compiled into a SPIR-V emitter.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What the pairs of AMD's shader ISAs as guests and SPIR-V (src/isa/spirv)
;;;; as a host share: GCN's (gfx7, src/isa/gcn, the PS4's; gcnspv.lisp) and
;;;; RDNA's (gfx10, src/isa/rdna, the PS5's; rdnaspv.lisp). Each ISA's files
;;;; name what is its own (its families and fields, its semantics' table);
;;;; the translator's state, the semantics compiler and the run-time
;;;; translator (amdspvt.lisp) are written once. A wave runs 32 or 64 lanes
;;;; in step under EXEC; a SPIR-V invocation is one lane. So an opcode's
;;;; semantics, one lane's (src/isa/gcn/sem.lisp and src/isa/rdna/sem.lisp,
;;;; generated from AMD's guides by tools/gcngen), is what the invocation
;;;; computes:
;;;;
;;;;   (defgcnsem v_mad_f32 32 (gcn-d (fadd :f32 :rne (fmul :f32 :rne (gcn-s 0) (gcn-s 1)) (gcn-s 2))))
;;;;
;;;; (RDNA's forms are the same, named rdna-) becomes at build time, by
;;;; DEFINE-AMDSPV-LANES below (its instances: GCNSPV-LANE, RDNASPV-LANE), the branch of an
;;;; emitter that writes OpFMul and OpFAdd on the sources' ids and the
;;;; destination's store. The core vocabulary maps onto SPIR-V operation by
;;;; operation (the table in GX-COMPILE): the IEEE primitives in round to
;;;; nearest even onto the float instructions (Vulkan's precision, not GCN's
;;;; own: the pair's policy, docs/shade.md), the integer forms on u32 ids
;;;; (signedness is the operation's: (sext 32 x) marks a signed read), the
;;;; 0/1 results of comparisons (b2i, flt) as bools. A form it does not know
;;;; leaves the opcode to the hand-written part of the translator
;;;; (src/isel/amdspvt.lisp) or untranslated; *GCNSPV-UNCOVERED* lists them
;;;; with the form, at build time.
;;;;
;;;; Lane masks. VCC, EXEC and the SGPR pairs a compare writes are 64 bits,
;;;; one per lane; an invocation keeps its own bit as bit 0 of the low dword
;;;; (the high dword as the bitwise operations make it): every 64-bit bitwise
;;;; opcode is lane-wise, so s_and_saveexec_b64 and s_andn2_b64 keep the bit
;;;; right; a compare writes (b, 0). What crosses lanes (s_bcnt1 of EXEC, a
;;;; literal mask of some lanes) is not modelled (README.md); SCC after a
;;;; 64-bit mask operation says whether this lane's bit is set, so a branch on
;;;; it is per invocation, as structured control flow wants.
;;;;
;;;; Writes: a VALU result is stored only where the lane's EXEC bit is set
;;;; (OpSelect of the old and new values), a compare's bit is ANDed with it.
;;;;
;;;; The ISAs. The state's ISA (GX-ISA, GW-ISA: +AMD-GFX7+, +AMD-GFX10+)
;;;; picks each ISA's reading of an instruction (AMD-ISA-CASE: only the ISAs
;;;; the build loads are named). The translator reads an instruction through
;;;; its family as the families of both ISAs share them (GFMT: SOP2 ... MIMG,
;;;; SMEM for GCN's SMRD), and its fields where both ISAs put them; where the
;;;; ISAs differ the ISA's own file answers (gcnspv.lisp, rdnaspv.lisp).

(in-package :isel)

;;; ---- the ISAs ------------------------------------------------------------------------------------------

(defconstant +amd-gfx7+ 0)          ; GCN 2 (Sea Islands): src/isa/gcn
(defconstant +amd-gfx10+ 1)         ; RDNA: src/isa/rdna

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; the ISAs whose part of the pair the build loads (gcnspv.lisp :gcn, rdnaspv.lisp :rdna)
  (defvar *amdspv-isas* nil))

(defmacro amd-isa-case (isa gcn rdna)
  "GCN when ISA is +AMD-GFX7+, RDNA when it is +AMD-GFX10+; a build that loads one ISA's part has only its form"
  (let ((g (member :gcn *amdspv-isas*)) (r (member :rdna *amdspv-isas*)))
    (cond ((and g r) `(if (= ,isa +amd-gfx10+) ,rdna ,gcn))
          (r rdna)
          (t gcn))))

;; the families as the translator names them, the same in both ISAs (each ISA's file maps its own onto
;; these: GCN-AFMT, RDNA-AFMT); 255 none of them
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *amd-families*
    '(sop2 sopk sop1 sopc sopp smem vop2 vop1 vopc vop3a vop3b vintrp exp mubuf mtbuf mimg ds)))
(defmacro gfmt (name)
  "the family NAME's number (SMRD, GCN's name of its scalar memory family, is SMEM)"
  (or (position (if (string= (symbol-name name) "SMRD") "SMEM" (symbol-name name)) *amd-families*
                :key #'symbol-name :test #'string=)
      (error "no AMD family ~A" name)))

;;; ---- the translator's state (the run-time part is amdspvt.lisp) ------------------------------------

(defmacro define-gcn-xl (&rest slots)
  `(defstruct (gcn-xl (:conc-name gx-))
     (words (isa.spirv::make-spv-words) :type (simple-array (unsigned-byte 32) (,(isa.spirv::spv-total-words))))
     ,@slots))

(define-gcn-xl
  (sh (isa.spirv::make-spv-shader) :type isa.spirv::spv-shader)
  (count 0 :type u32)
  ;; registers: Private u32 variables made on first use; SGPR 0..127 (VCC 106/107, M0 124, EXEC 126/127),
  ;; VGPR 0..255; SCC a Private bool
  (sgpr-var (make-array 128 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (128)))
  (vgpr-var (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (256)))
  (scc-id 0 :type u32)
  (p-priv-u32 0 :type u32) (p-uni-u32 0 :type u32) (data-var 0 :type u32)
  ;; the instruction being translated: its opcode index, format, dwords, literal
  (op 0 :type s32) (fmt 0 :type u8) (lo 0 :type u32) (hi 0 :type u32) (literal 0 :type u32)
  (failed 0 :type u32)                  ; the first opcode index that could not be translated + 1
  (depth 0 :type u32)                   ; the structured constructs open (amdspvt.lisp)
  ;; the fragment stage's SPI_PS_INPUT_CNTL_0..31 (the caller's, before translating)
  (ps-cntl (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (32)))
  ;; a rectangle list's vertex stage (the caller's, before translating; amdspvt.lisp "rectangles"): the
  ;; program run once per corner given, its exports kept in Private vec4s (RECT-VAR: pass * 32 + slot)
  (rect 0 :type u8) (rect-pass 0 :type u8) (rect-used 0 :type u32)
  (rect-var (make-array 96 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (96)))
  ;; a compute stage (the caller's, before translating): COMPUTE_PGM_RSRC2, COMPUTE_NUM_THREAD_X/Y/Z,
  ;; the SPIR-V ImageFormat of each storage image the walk numbered (0: none known); LDS (DS-VAR, a
  ;; Workgroup array of LDS-DWORDS u32, made on first use)
  (cs-rsrc2 0 :type u32) (cs-x 1 :type u32) (cs-y 1 :type u32) (cs-z 1 :type u32)
  (sto-format (make-array 4 :element-type '(unsigned-byte 32) :initial-element 0) :type (simple-array (unsigned-byte 32) (4)))
  (lds-dwords 0 :type u32) (lds-var 0 :type u32) (p-wg-u32 0 :type u32)
  (stage 0 :type u8)
  (isa 0 :type u8))                     ; +amd-gfx7+, +amd-gfx10+ (the walk's: GW-ISA)

(defmacro gx-m (x) `(isa.spirv::sps-m (gx-sh ,x)))
(defmacro gx-tu (x) `(isa.spirv::sps-t-u32 (gx-sh ,x)))
(defmacro gx-tf (x) `(isa.spirv::sps-t-f32 (gx-sh ,x)))
(defmacro gx-tb (x) `(isa.spirv::sps-t-bool (gx-sh ,x)))

(defmacro gx-ext (x name type &rest args)
  "GLSL.std.450's instruction NAME (a string) on ARGS -> its id; the number taken at expansion"
  `(isa.spirv:spv-op (gx-m ,x) OpExtInst ,type :new (isa.spirv::sps-glsl-id (gx-sh ,x))
                     ,(isa.spirv::spvi-opcode (isa.spirv::spv-find-inst name "GLSL.std.450")) ,@args))

(defun gx-c (x u)
  "the u32 constant U"
  (declare (type gcn-xl x) (type u32 u))
  (isa.spirv::sps-u32 (gx-sh x) u))

(defun gx-cf (x bits)
  "the f32 constant of BITS"
  (declare (type gcn-xl x) (type u32 bits))
  (isa.spirv::sps-const (gx-sh x) 0 bits))

(defun gx-bool (x b)
  (declare (type gcn-xl x) (type u1 b))
  (isa.spirv::sps-const (gx-sh x) 4 b))

;; conversions between the compiler's kinds: :u (u32), :f (f32 bits), :b (bool)
(defun gx-u-of-f (x id) (declare (type gcn-xl x) (type u32 id)) (isa.spirv:spv-op (gx-m x) OpBitcast (gx-tu x) :new id))
(defun gx-f-of-u (x id) (declare (type gcn-xl x) (type u32 id)) (isa.spirv:spv-op (gx-m x) OpBitcast (gx-tf x) :new id))
(defun gx-u-of-b (x id)
  (declare (type gcn-xl x) (type u32 id))
  (isa.spirv:spv-op (gx-m x) OpSelect (gx-tu x) :new id (gx-c x 1) (gx-c x 0)))
(defun gx-b-of-u (x id)
  (declare (type gcn-xl x) (type u32 id))
  (isa.spirv:spv-op (gx-m x) OpINotEqual (gx-tb x) :new id (gx-c x 0)))

;;; ---- the semantics compiler (build time) -------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *gcnspv-uncovered* nil)

  (defun gx-name (f)
    "the name of F's operator; RDNA's lane forms (RDNA-S ...) by the GCN names they share (GCN-S ...)"
    (and (consp f) (symbolp (car f))
         (let ((n (symbol-name (car f))))
           (if (eql (search "RDNA-" n) 0) (concatenate 'string "GCN-" (subseq n 5)) n))))

  (defun gx-conv (code from to)
    "CODE of kind FROM as kind TO"
    (cond ((eq from to) code)
          ((and (eq from :f) (eq to :u)) `(gx-u-of-f x ,code))
          ((and (eq from :u) (eq to :f)) `(gx-f-of-u x ,code))
          ((and (eq from :b) (eq to :u)) `(gx-u-of-b x ,code))
          ((and (eq from :u) (eq to :b)) `(gx-b-of-u x ,code))
          ((and (eq from :b) (eq to :f)) `(gx-f-of-u x (gx-u-of-b x ,code)))
          ((and (eq from :f) (eq to :b)) `(gx-b-of-u x (gx-u-of-f x ,code)))
          (t (throw 'gx-fail (list :conv from to)))))

  (defvar *gx-env* nil)          ; let-bound names -> (code kind signed)
  (defvar *gx-float-op* nil)     ; the opcode's sources are floats: modifiers (abs, neg) apply
  (defvar *gx-half* :lo)         ; a 64-bit opcode: which dword is being compiled

  (defun gx-want (form want)
    "FORM compiled as kind WANT -> code"
    (multiple-value-bind (code kind) (gx-compile form want)
      (gx-conv code kind want)))

  (defun gx-signed-p (form)
    (or (equal (gx-name form) "SEXT")
        (and (symbolp form) (third (assoc form *gx-env*)))))

  (defun gx-int-args (args)
    (mapcar (lambda (a) (gx-want a :u)) args))

  (defun gx-cmp (op a b fl)
    "an integer comparison: OP a CL comparison name"
    (let* ((s (or (gx-signed-p a) (gx-signed-p b)))
           (sop (cdr (assoc op (if s '(("<" . OpSLessThan) ("<=" . OpSLessThanEqual) (">" . OpSGreaterThan)
                                       (">=" . OpSGreaterThanEqual) ("=" . OpIEqual) ("/=" . OpINotEqual))
                                   '(("<" . OpULessThan) ("<=" . OpULessThanEqual) (">" . OpUGreaterThan)
                                     (">=" . OpUGreaterThanEqual) ("=" . OpIEqual) ("/=" . OpINotEqual)))
                            :test #'string=))))
      (declare (ignore fl))
      (unless sop (throw 'gx-fail (list :cmp op)))
      `(isa.spirv:spv-op (gx-m x) ,(intern (symbol-name sop) :isa.spirv) (gx-tb x) :new ,(gx-want a :u) ,(gx-want b :u))))

  (defun gx-spv (op kind type &rest args)
    `(isa.spirv:spv-op (gx-m x) ,(intern (symbol-name op) :isa.spirv) ,(ecase type (:u '(gx-tu x)) (:f '(gx-tf x)) (:b '(gx-tb x)))
             :new ,@args))

  (defun gx-glsl (name type &rest args)
    `(gx-ext x ,(symbol-name name) ,(ecase type (:u '(gx-tu x)) (:f '(gx-tf x))) ,@args))

  (defun gx-compile (f want)
    "FORM -> (values code kind): code that emits SPIR-V and gives the result's id"
    (let ((n (gx-name f)))
      (cond
        ((integerp f) (values `(gx-c x ,(ldb (byte 32 0) f)) :u))
        ((and (symbolp f) (assoc f *gx-env*))
         (let ((e (assoc f *gx-env*))) (values (second e) (fourth e))))
        ((null n) (throw 'gx-fail (list :atom f)))
        ;; the lane's state
        ((string= n "GCN-S")
         (if (and *gx-float-op* (eq want :f))
             (values `(gx-srcf x ,(second f)) :f)
             (values `(gx-src x ,(second f) ,(if (eq *gx-half* :hi) 1 0)) :u)))
        ((string= n "GCN-D") (values `(gx-dold x ,(if (eq *gx-half* :hi) 1 0)) :u))
        ((string= n "GCN-SCC") (values '(gx-scc x) :b))
        ((string= n "GCN-VCC") (values '(gx-vcc-in x) :b))
        ((string= n "GCN-EXEC") (values `(gx-sgpr x ,(if (eq *gx-half* :hi) 127 126)) :u))
        ((string= n "GCN-LANE") (values `(gx-lane-of x ,(gx-want (second f) :u)) :b))
        ((string= n "GCN-SIMM16") (values '(gx-c x (ldb (byte 16 0) (gx-lo x))) :u))
        ((string= n "GCN-K") (values '(gx-c x (gx-literal x)) :u))
        ((string= n "FCONST") (values `(gx-cf x ,(f32-bits (float (third f) 1.0))) :f))
        ;; floats: the IEEE primitives (rounding: SPIR-V's own)
        ((member n '("FADD" "FSUB" "FMUL" "FDIV") :test #'string=)
         (values (gx-spv (cdr (assoc n '(("FADD" . OpFAdd) ("FSUB" . OpFSub) ("FMUL" . OpFMul) ("FDIV" . OpFDiv))
                                     :test #'string=))
                         :f :f (gx-want (fourth f) :f) (gx-want (fifth f) :f))
                 :f))
        ((string= n "FFMA") (values (gx-glsl 'Fma :f (gx-want (fourth f) :f) (gx-want (fifth f) :f) (gx-want (sixth f) :f)) :f))
        ((string= n "FSQRT") (values (gx-glsl 'Sqrt :f (gx-want (fourth f) :f)) :f))
        ((member n '("FMINNUM" "FMIN") :test #'string=) (values (gx-glsl 'NMin :f (gx-want (third f) :f) (gx-want (fourth f) :f)) :f))
        ((member n '("FMAXNUM" "FMAX") :test #'string=) (values (gx-glsl 'NMax :f (gx-want (third f) :f) (gx-want (fourth f) :f)) :f))
        ((string= n "FNEG") (values (gx-spv 'OpFNegate :f :f (gx-want (third f) :f)) :f))
        ((string= n "FROUND-INT")
         (values (gx-glsl (case (third f) (:rtz 'Trunc) ((:rtn :rdn) 'Floor) ((:rtp :rup) 'Ceil) (:rne 'RoundEven)
                            (otherwise (throw 'gx-fail (list :round (third f)))))
                          :f
                          (gx-want (fourth f) :f))
                 :f))
        ((string= n "GCN-EXP2") (values (gx-glsl 'Exp2 :f (gx-want (second f) :f)) :f))
        ((string= n "GCN-LOG2") (values (gx-glsl 'Log2 :f (gx-want (second f) :f)) :f))
        ((string= n "GCN-SIN") (values (gx-glsl 'Sin :f (gx-want (second f) :f)) :f))
        ((string= n "GCN-COS") (values (gx-glsl 'Cos :f (gx-want (second f) :f)) :f))
        ((string= n "GCN-LDEXP")
         (values `(gx-ext x "LDEXP" (gx-tf x) ,(gx-want (second f) :f)
                                       (isa.spirv:spv-op (gx-m x) OpBitcast (isa.spirv::sps-t-i32 (gx-sh x)) :new
                                               ,(gx-want (third f) :u)))
                 :f))
        ((string= n "INT-TO-F")
         (let ((a (fourth f)))
           (if (gx-signed-p a)
               (values (gx-spv 'OpConvertSToF :f :f (gx-want a :u)) :f)
               (values (gx-spv 'OpConvertUToF :f :f (gx-want a :u)) :f))))
        ((string= n "FCVT-TO-INT")
         ;; GCN saturates (and gives 0 for a NaN); Vulkan leaves out-of-range conversions undefined
         (values (gx-spv (if (minusp (fifth f)) 'OpConvertFToS 'OpConvertFToU) :u :u (gx-want (fourth f) :f)) :u))
        ((and (string= n "FCVT") (eq (second f) :f16))
         ;; packHalf2x16(vec2(a, 0)): round to nearest even, not v_cvt_pkrtz's toward zero (README.md)
         (values `(gx-ext x "PACKHALF2X16" (gx-tu x)
                                       (isa.spirv:spv-op (gx-m x) OpCompositeConstruct (isa.spirv::sps-t-v2f32 (gx-sh x)) :new
                                               ,(gx-want (fifth f) :f) (gx-cf x 0)))
                 :u))
        ((and (string= n "FCVT") (eq (second f) :f32))
         (values `(isa.spirv:spv-op (gx-m x) OpCompositeExtract (gx-tf x) :new
                          (gx-ext x "UNPACKHALF2X16" (isa.spirv::sps-t-v2f32 (gx-sh x))
                                               ,(gx-want (fifth f) :u))
                          0)
                 :f))
        ((member n '("FLT" "FLE" "FEQ") :test #'string=)
         (values (gx-spv (cdr (assoc n '(("FLT" . OpFOrdLessThan) ("FLE" . OpFOrdLessThanEqual) ("FEQ" . OpFOrdEqual))
                                     :test #'string=))
                         :b :b (gx-want (third f) :f) (gx-want (fourth f) :f))
                 :b))
        ((string= n "FUNORD")
         (values (gx-spv 'OpLogicalOr :b :b (gx-spv 'OpIsNan :b :b (gx-want (third f) :f))
                         (gx-spv 'OpIsNan :b :b (gx-want (fourth f) :f)))
                 :b))
        ;; integers
        ((string= n "WRAP")
         (unless (member (second f) '(32 64)) (throw 'gx-fail (list :wrap (second f))))
         (let* ((e (third f)) (m (gx-name e)))
           (cond ((equal m "ASH") (gx-compile e :u))
                 ((equal m "LOGNOT") (values (gx-spv 'OpNot :u :u (gx-want (second e) :u)) :u))
                 ((equal m "SEXT") (gx-compile e :u))
                 (t (gx-compile e want)))))
        ((string= n "SEXT")
         (cond ((eql (second f) 32) (values (gx-want (third f) :u) :u))
               ((integerp (second f))
                (values (gx-glsl-bfe t (gx-want (third f) :u) 0 (second f)) :u))
               (t (throw 'gx-fail (list :sext (second f))))))
        ((and (member n '("+" "-" "*") :test #'string=) (= (length f) 3))
         (values (gx-spv (cdr (assoc n '(("+" . OpIAdd) ("-" . OpISub) ("*" . OpIMul)) :test #'string=)) :u :u
                         (gx-want (second f) :u) (gx-want (third f) :u))
                 :u))
        ((and (string= n "-") (= (length f) 2)) (values (gx-spv 'OpSNegate :u :u (gx-want (second f) :u)) :u))
        ((member n '("LOGAND" "LOGIOR" "LOGXOR") :test #'string=)
         ;; each argument compiled once; bools stay bools when every argument is one
         (let* ((args (mapcar (lambda (a) (multiple-value-list (gx-compile a :u))) (cdr f)))
                (bool (every (lambda (a) (eq (second a) :b)) args))
                (k (if bool :b :u))
                (op (cdr (assoc n (if bool '(("LOGAND" . OpLogicalAnd) ("LOGIOR" . OpLogicalOr) ("LOGXOR" . OpLogicalNotEqual))
                                      '(("LOGAND" . OpBitwiseAnd) ("LOGIOR" . OpBitwiseOr) ("LOGXOR" . OpBitwiseXor)))
                                :test #'string=))))
           (values (reduce (lambda (a b) (gx-spv op k k a b))
                           (mapcar (lambda (a) (gx-conv (first a) (second a) k)) args))
                   k)))
        ((string= n "ASH")
         (let ((a (second f)) (s (third f)))
           (if (equal (gx-name s) "-")
               (values (gx-spv (if (gx-signed-p a) 'OpShiftRightArithmetic 'OpShiftRightLogical) :u :u
                               (gx-want a :u) (gx-want (second s) :u))
                       :u)
               (values (gx-spv 'OpShiftLeftLogical :u :u (gx-want a :u) (gx-want s :u)) :u))))
        ((string= n "LDB")
         (let ((w (second (second f))) (p (third (second f))))
           (values (gx-glsl-bfe nil (gx-want (third f) :u) p w) :u)))
        ((member n '("MIN" "MAX") :test #'string=)
         (let ((s (some #'gx-signed-p (cdr f))))
           (values (reduce (lambda (a b) (gx-glsl (if (string= n "MIN") (if s 'SMin 'UMin) (if s 'SMax 'UMax)) :u a b))
                           (gx-int-args (cdr f)))
                   :u)))
        ((string= n "ABS") (values (gx-glsl 'SAbs :u (gx-want (second f) :u)) :u))
        ((string= n "POPCNT") (values (gx-spv 'OpBitCount :u :u (gx-want (third f) :u)) :u))
        ((member n '("<" "<=" ">" ">=" "=" "/=") :test #'string=)
         (values (gx-cmp n (second f) (third f) nil) :b))
        ((string= n "B2I") (gx-compile (second f) :b))
        ((string= n "AND") (values (reduce (lambda (a b) (gx-spv 'OpLogicalAnd :b :b a b))
                                           (mapcar (lambda (a) (gx-want a :b)) (cdr f)))
                                   :b))
        ((string= n "IF")
         (let* ((c (gx-want (second f) :b)))
           (multiple-value-bind (a ka) (gx-compile (third f) want)
             (multiple-value-bind (b kb) (gx-compile (fourth f) want)
               (let ((k (if (and (eq ka :f) (eq kb :f)) :f (if (and (eq ka :b) (eq kb :b)) :b :u))))
                 (values (gx-spv 'OpSelect k k c (gx-conv a ka k) (gx-conv b kb k)) k))))))
        ((string= n "LET")
         (let ((binds (mapcar (lambda (b)
                                (multiple-value-bind (code kind) (gx-compile (second b) :u)
                                  (list (first b) (gensym (symbol-name (first b))) (gx-signed-p (second b)) kind code)))
                              (second f))))
           (let ((*gx-env* (append (mapcar (lambda (b) (list (first b) (second b) (third b) (fourth b))) binds) *gx-env*)))
             (multiple-value-bind (code kind) (gx-compile (car (last f)) want)
               (values `(let ,(mapcar (lambda (b) (list (second b) (fifth b))) binds) ,code) kind)))))
        ((member n '("CARRY-OUT" "BORROW-OUT" "ADD-OVERFLOW" "SUB-OVERFLOW") :test #'string=)
         (values `(,(intern (concatenate 'string "GX-" n) :isel) x ,@(gx-int-args (cddr f))) :b))
        (t (throw 'gx-fail (list :form n))))))

  (defun gx-glsl-bfe (signed base offset width)
    "OpBitField[SU]Extract of BASE (code) at the constant or code OFFSET and WIDTH"
    `(isa.spirv:spv-op (gx-m x) ,(if signed 'isa.spirv::OpBitFieldSExtract 'isa.spirv::OpBitFieldUExtract) (gx-tu x) :new ,base
             ,(if (integerp offset) `(gx-c x ,offset) offset) ,(if (integerp width) `(gx-c x ,width) width)))

  (defun gx-float-sem-p (name)
    "the opcode NAME's sources are floats (abs and neg modifiers apply): its name ends in _f32 or a _f32 part"
    (let ((s (string-downcase (string name))))
      (or (search "_f32" s) (search "_f16" s))))

  (defun gx-statement (form)
    "one write of a semantics body -> (variable value-code store-code): the value read first, stored after"
    (let ((n (gx-name form)) (v (gensym "V")) (hi (if (eq *gx-half* :hi) 1 0)))
      (cond ((string= n "GCN-D")
             (multiple-value-bind (code kind) (gx-compile (second form) (if *gx-float-op* :f :u))
               (let ((k (if (eq kind :b) :b :u)))
                 (list v (gx-conv code kind k) `(gx-write-d x ,v ,(if (eq k :b) 1 0) ,hi)))))
            ((string= n "GCN-SET-SCC") (list v (gx-want (second form) :b) `(gx-write-scc x ,v)))
            ((string= n "GCN-SET-VCC") (list v (gx-want (second form) :b) `(gx-write-vcc x ,v)))
            ((string= n "GCN-SET-EXEC")
             (multiple-value-bind (code kind) (gx-compile (second form) :u)
               (list v (if (eq kind :b) `(gx-u-of-b x ,code) (gx-conv code kind :u))
                     `(gx-write-sgpr x ,(+ 126 hi) ,v))))
            (t (throw 'gx-fail (list :statement n))))))

  (defun gx-scc64 (form)
    "a 64-bit opcode's SCC = (b2i (/= X 0)): X's two dwords ORed, tested"
    (let ((e (second form)) (v (gensym "SCC")))
      (unless (and (equal (gx-name e) "B2I") (equal (gx-name (second e)) "/=") (eql (third (second e)) 0))
        (throw 'gx-fail (list :scc64)))
      (list v `(gx-b-of-u x (isa.spirv:spv-op (gx-m x) OpBitwiseOr (gx-tu x) :new
                                    ,(let ((*gx-half* :lo)) (gx-want (second (second e)) :u))
                                    ,(let ((*gx-half* :hi)) (gx-want (second (second e)) :u))))
            `(gx-write-scc x ,v))))

  (defun gx-body (name width body)
    "the emitter code of the semantics BODY of opcode NAME of WIDTH bits (every value read before any write),
     or nil when a form is not covered"
    (let* ((*gx-float-op* (gx-float-sem-p name))
           (r (catch 'gx-fail
                (let ((stmts
                        (if (= width 64)
                            ;; a 64-bit (bitwise, lane-mask) opcode: each dword; SCC from both
                            (let ((plain (remove "GCN-SET-SCC" body :key #'gx-name :test #'equal))
                                  (scc (find "GCN-SET-SCC" body :key #'gx-name :test #'equal)))
                              (append (let ((*gx-half* :lo)) (mapcar #'gx-statement plain))
                                      (let ((*gx-half* :hi)) (mapcar #'gx-statement plain))
                                      (and scc (list (gx-scc64 scc)))))
                            (mapcar #'gx-statement body))))
                  `(let* ,(mapcar (lambda (s) (list (first s) (second s))) stmts)
                     (declare (type u32 ,@(mapcar #'first stmts)))
                     ,@(mapcar #'third stmts)
                     1)))))
      (if (and (consp r) (keywordp (car r)))
          (progn (push (list name r) *gcnspv-uncovered*) nil)
          r))))

;;; ---- the walk's reading of the scalar semantics (build time) -------------------------------------------
;;;
;;; The SALU opcodes' semantics evaluated on the walk's values (amdspvt.lisp: GW-SALU, GW-SALU-RDNA, from
;;; each ISA's DEFINE-<ISA>-WALK-SALU). A shift by a variable count is GW-ASH (bounded: the count from a
;;; field of up to 7 bits would make the evaluator's integers 128 bits and more)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun gw-bound-shifts (f)
    (cond ((atom f) f)
          ((and (eq (car f) 'ash) (not (integerp (third f))))
           `(gw-ash (wrap 64 ,(gw-bound-shifts (second f))) ,(gw-bound-shifts (third f))))
          (t (mapcar #'gw-bound-shifts f)))))

;;; ---- the generated emitter ------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun amdspv-sem-ops (isa fmts)
    "(index name width body) of ISA's (:gcn, :rdna) opcodes with semantics in the families FMTS"
    (if (eq isa :rdna) (rdnaspv-sem-ops fmts) (gcnspv-sem-ops fmts)))
  (defun amdspv-wide-ok (f)
    "RDNA's 64-bit scalar semantics (64-bit values) compiled dword by dword: only when every form of F is
     bitwise (or a choice, a test against 0), as the lane masks they work on want"
    (cond ((atom f) t)
          ((not (symbolp (car f))) nil)
          ((member (symbol-name (car f))
                   '("RDNA-D" "RDNA-S" "RDNA-SET-SCC" "RDNA-SCC" "RDNA-EXEC" "RDNA-SET-EXEC" "LOGAND" "LOGIOR"
                     "LOGXOR" "LOGNOT" "WRAP" "IF" "/=" "B2I")
                   :test #'string=)
           (every #'amdspv-wide-ok (cdr f)))
          (t nil))))

(defmacro define-amdspv-lanes (prefix isa)
  "PREFIX-LANE: the SPIR-V of the instruction in X whose opcode index is OP, from its semantics -> 1, or 0
   when the opcode has none covered; ISA (:gcn, :rdna) the ALU opcodes'. One branch per semantics (an
   opcode of several encodings, VOP2 and VOP3a, shares it), in functions of 32 (one large function is
   more than ctil lowers well)"
  (flet ((name (fmt &rest args) (intern (apply #'format nil fmt (symbol-name prefix) args) :isel)))
    (let ((sems nil) (index nil) (codes (make-hash-table :test 'equal)))
      (dolist (o (amdspv-sem-ops isa '("sop2" "sop1" "sopk" "sopc" "vop2" "vop1" "vopc" "vop3a" "vop3b")))
        (destructuring-bind (op-index op-name width body) o
          (let ((k (gethash (cons (gx-float-sem-p op-name) body) codes)))
            (unless (or k (and (eq isa :rdna) (= width 64) (not (amdspv-wide-ok body))))
              (let ((code (gx-body op-name width body)))
                (when code
                  (setq sems (append sems (list code)) k (- (length sems) 1))
                  (setf (gethash (cons (gx-float-sem-p op-name) body) codes) k))))
            (when k (push (cons op-index k) index)))))
      (let ((groups (loop for g from 0 below (ceiling (length sems) 32) collect g)))
        `(progn
           ,@(loop for g in groups
                   collect `(defun ,(name "~A-SEM-~D" g) (x k)
                              (declare (type gcn-xl x) (type u32 k))
                              (case k
                                ,@(loop for j from (* g 32) below (min (length sems) (* (+ g 1) 32))
                                        collect `(,j ,(nth j sems)))
                                (otherwise 0))))
           (defun ,(name "~A-SEM-OF") (op)
             "the semantics number of opcode index OP, #xFFFF for none"
             (declare (type s32 op))
             (case op
               ,@(mapcar (lambda (e) `(,(car e) ,(cdr e))) (sort (copy-list index) #'< :key #'car))
               (otherwise #xFFFF)))
           (defun ,(name "~A-LANE") (x op)
             (declare (type gcn-xl x) (type s32 op))
             (let ((k (,(name "~A-SEM-OF") op)))
               (declare (type u32 k))
               (case (floor k 32)
                 ,@(loop for g in groups collect `(,g (,(name "~A-SEM-~D" g) x k)))
                 (otherwise 0)))))))))
