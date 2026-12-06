;;;; vfpu.lisp - the Allegrex's VFPU (coprocessor 2): its registers as vectors and matrices, the prefixes, moves, loads, stores, arithmetic.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The encodings are pspdev's binutils' (gen/opcodes.lisp, the VFPU entries
;;;; of its allegrex target [PSPBINUTILS]: one instruction per vector size,
;;;; vadd.s .p .t .q); the operations, and every result no manual gives, are
;;;; what PPSSPP measured on the console [PPSSPP] (Core/MIPS/InterpreterVFPU.cpp,
;;;; MIPSVFPUUtils.cpp, read for facts; the hardware test it names follows a
;;;; value). Every DEFMIPS here is (:only :allegrex).
;;;;
;;;; Registers (mips-vfr): 128 singles, numbered as the encodings number a
;;;; single, S<m><c><r> = m*4 + c + r*32 (matrix m, column c, row r). A vector
;;;; of N lanes is named by its first single and a transposition bit (bit 5,
;;;; N above 1): lane i of a column vector is the single of row r+i, of a row
;;;; vector the single of column r+i (VFPU-LANE). A matrix of side N is N
;;;; vectors, one per column (VFPU-MLANE). Control registers (mips-vfc): 0 the
;;;; S prefix, 1 the T prefix, 2 the D prefix, 3 CC, 4 INF4, 5 and 6 reserved,
;;;; 7 REV, 8 to 15 the random generator's state.
;;;;
;;;; The prefixes (VPFXS, VPFXT, VPFXD) change the next VFPU instruction's
;;;; operands and result, then go back to none (S and T 000000E4h, D 0): an
;;;; S or T prefix's lane i takes operand lane (bits 2i+1..2i), or a constant
;;;; (bit 12+i, the constant 0 1 2 1/2 3 1/3 1/4 1/6 by those bits and bit
;;;; 8+i), its magnitude (bit 8+i), negated (bit 16+i); a D prefix's lane i
;;;; saturates the result (bits 2i+1..2i: 1 to [0, 1], 3 to [-1, 1]) and
;;;; keeps it out of the register (bit 8+i). A swizzle past the vector's last
;;;; lane gives the lane a zero.
;;;;
;;;; The arithmetic is IEEE single precision rounded to nearest, with
;;;; denormal operands read as zeros and denormal results flushed to zeros,
;;;; and a NaN result 7F800001h with the operands' signs' xor ([PPSSPP]
;;;; vfpu_mul, vfpu_div, "assumed to be bitwise-exact to PSP", issue 21070;
;;;; a result whose exact value lies in [FLT_MIN - FLT_TRUE_MIN/2,
;;;; FLT_MIN - FLT_TRUE_MIN/4) is FLT_MIN here, a zero on the console).
;;;; VADD and VSUB take the same rules *(unverified: the reference covers
;;;; VMUL and VDIV)*. VDOT's sum is its own (VFPU-DOT).

(in-package :isa.mips)

(defmacro vfr (k) `(aref (mips-vfr cpu) ,k))
(defmacro vfc (k) `(aref (mips-vfc cpu) ,k))

;; the single of lane I of the N-lane vector REG (header)
(defun vfpu-lane (reg n i)
  (declare (type (unsigned-byte 8) reg n i))
  (let* ((mtx (ldb (byte 3 2) reg)) (col (ldb (byte 2 0) reg))
         (tr (if (= n 1) 0 (ldb (byte 1 5) reg)))
         (row (case n (1 (ldb (byte 2 5) reg)) (3 (ldb (byte 1 6) reg)) (t (logand (ldb (byte 2 5) reg) 2))))
         (r (logand (+ row i) 3)))
    (if (= tr 1)
        (+ (* mtx 4) r (* col 32))
        (+ (* mtx 4) col (* r 32)))))

;; the single of row I, column J of the side-N matrix REG
(defun vfpu-mlane (reg n i j)
  (declare (type (unsigned-byte 8) reg n i j))
  (let* ((mtx (ldb (byte 3 2) reg)) (col (ldb (byte 2 0) reg))
         (tr (if (= n 1) 0 (ldb (byte 1 5) reg)))
         (row (case n (1 (ldb (byte 2 5) reg)) (3 (ldb (byte 1 6) reg)) (t (logand (ldb (byte 2 5) reg) 2))))
         (r (logand (+ row i) 3)) (c (logand (+ col j) 3)))
    (if (= tr 1)
        (+ (* mtx 4) r (* c 32))
        (+ (* mtx 4) c (* r 32)))))

;; the prefixes' constants, by swizzle + 4 * abs [PPSSPP] vfpuPrefixConstants
(defun vfpu-pfx-const (k)
  (declare (type (unsigned-byte 8) k))
  (case k (0 0) (1 #x3F800000) (2 #x40000000) (3 #x3F000000) (4 #x40400000) (5 #x3EAAAAAB) (6 #x3E800000)
        (t #x3E2AAAAB)))

;; lane I of the N-lane vector REG through the S or T prefix PFX (header)
(defun vfpu-src (cpu pfx reg n i)
  (declare (type mips cpu) (type (unsigned-byte 32) pfx) (type (unsigned-byte 8) reg n i))
  (let* ((sw (ldb (byte 2 (* 2 i)) pfx)) (abs (ldb (byte 1 (+ 8 i)) pfx))
         (v (if (= (ldb (byte 1 (+ 12 i)) pfx) 1)
                (vfpu-pfx-const (+ sw (* 4 abs)))
                (let ((x (if (< sw n) (aref (mips-vfr cpu) (vfpu-lane reg n sw)) 0)))
                  (if (= abs 1) (logand x #x7FFFFFFF) x)))))
    (if (= (ldb (byte 1 (+ 16 i)) pfx) 1) (logxor v #x80000000) v)))

;; is lane I's swizzle in PFX past the N-lane vector (a zero result) [PPSSPP] RetainInvalidSwizzleST
(defun vfpu-past (pfx n i)
  (declare (type (unsigned-byte 32) pfx) (type (unsigned-byte 8) n i))
  (and (= (ldb (byte 1 (+ 12 i)) pfx) 0) (>= (ldb (byte 2 (* 2 i)) pfx) n)))

;; V saturated as lane I of the D prefix DP says: 1 to [0, 1], 3 to [-1, 1] (a NaN kept, -0 to +0
;; under [0, 1]) [PPSSPP] vfpu_clamp
(defun vfpu-sat (dp i v)
  (declare (type (unsigned-byte 32) dp v) (type (unsigned-byte 8) i))
  (case (ldb (byte 2 (* 2 i)) dp)
    (1 (cond ((= (fle :f32 #x3F800000 v) 1) #x3F800000) ((= (fle :f32 v 0) 1) 0) (t v)))
    (3 (cond ((= (fle :f32 #x3F800000 v) 1) #x3F800000) ((= (fle :f32 v #xBF800000) 1) #xBF800000) (t v)))
    (t v)))

;; write lane I of the N-lane vector REG: saturated, unless the D prefix masks it
(defun vfpu-dst (cpu reg n i v)
  (declare (type mips cpu) (type (unsigned-byte 8) reg n i) (type (unsigned-byte 32) v))
  (let ((dp (aref (mips-vfc cpu) 2)))
    (when (= (ldb (byte 1 (+ 8 i)) dp) 0)
      (setf (aref (mips-vfr cpu) (vfpu-lane reg n i)) (vfpu-sat dp i v)))
    nil))

;; the prefixes back to none, after the instruction they were for
(defun vfpu-eat (cpu)
  (declare (type mips cpu))
  (setf (aref (mips-vfc cpu) 0) #xE4 (aref (mips-vfc cpu) 1) #xE4 (aref (mips-vfc cpu) 2) 0)
  nil)

;; (defvfpu NAME (SIZES) ASM DOC BODY): one DEFMIPS per size (:s :p :t :q -> NAME.s ...), %N in BODY the
;; size's lane count
(defmacro defvfpu (name sizes asm doc &body body)
  `(progn
     ,@(loop for sz in sizes
             for n = (ecase sz (:s 1) (:p 2) (:t 3) (:q 4))
             for full = (intern (format nil "~A.~A" (symbol-name name) (symbol-name sz)) :isa.mips)
             collect `(defmips ,full (:only :allegrex) (:asm ,(string-downcase (symbol-name full)) ,@asm) (:doc ,doc)
                        ,@(subst n '%n body)))))

;; (vfpu-lanes N (I) EXPR): EXPR for each lane I of N, all computed before any is written to vd
(defmacro vfpu-lanes (n (i) expr)
  (let ((vars (loop for k below n collect (gensym "L"))))
    `(let (,@(loop for v in vars for k from 0 collect `(,v ,(subst k i expr))))
       ,@(loop for v in vars for k from 0 collect `(vfpu-dst cpu vd ,n ,k ,v))
       (vfpu-eat cpu))))

;;; ---- the prefixes and the moves -------------------------------------------------------

(defmips vpfxs (:only :allegrex) (:asm "vpfxs" vpfx) (:doc "Prefix for the S operand")
  (setf (vfc 0) (logand vpfx #xFFFFF)))
(defmips vpfxt (:only :allegrex) (:asm "vpfxt" vpfx) (:doc "Prefix for the T operand")
  (setf (vfc 1) (logand vpfx #xFFFFF)))
(defmips vpfxd (:only :allegrex) (:asm "vpfxd" vpfx) (:doc "Prefix for the destination")
  (setf (vfc 2) (logand vpfx #xFFF)))

;; MFV, MTV: a single and a GPR; MFVC, MTVC: a control register (128 + its number in the 8-bit field).
;; A write keeps a control register's writable bits: the prefixes' 20 (D's 12), CC's 6, INF4's 32; the
;; reserved ones and REV are read-only; the generator's state keeps 3F800000h's bits set [PPSSPP]
;; GetVFPUCtrlMask, GetVFPUCtrlSetBits (cpu/vfpu/vrnd)
(defun vfpu-ctrl-write (cpu k v)
  (declare (type mips cpu) (type (unsigned-byte 8) k) (type (unsigned-byte 32) v))
  (case k
    ((0 1) (setf (aref (mips-vfc cpu) k) (logand v #xFFFFF)))
    (2 (setf (aref (mips-vfc cpu) k) (logand v #xFFF)))
    (3 (setf (aref (mips-vfc cpu) k) (logand v #x3F)))
    (4 (setf (aref (mips-vfc cpu) k) v))
    ((5 6 7) nil)
    (t (setf (aref (mips-vfc cpu) k) (logior (logand v #xFFFFF) #x3F800000))))
  nil)

;; MFVC and MTVC's 8-bit field: below 128 a single (binutils' mfv and mtv), 128 to 143 a control
;; register, above nothing read or written (rt kept) [PPSSPP] Int_Mftv
(defmips mfvc (:only :allegrex) (:asm "mfvc" rt vcd) (:doc "Move from VFPU, a single or a control register")
  (cond ((< vcd 128) (set-reg gpr rt (vfr vcd)))
        ((< vcd 144) (set-reg gpr rt (vfc (- vcd 128))))))
(defmips mtvc (:only :allegrex) (:asm "mtvc" rt vcd) (:doc "Move to VFPU, a single or a control register")
  (cond ((< vcd 128) (setf (vfr vcd) (wrap 32 (reg gpr rt))))
        ((< vcd 144) (vfpu-ctrl-write cpu (- vcd 128) (wrap 32 (reg gpr rt))))))
;; VMFVC, VMTVC: a control register and a single (the 7-bit number of VMFVC's 8-bit field; past 15 a
;; zero read, nothing written) [PPSSPP] Int_Vmfvc, Int_Vmtvc
(defmips vmfvc (:only :allegrex) (:asm "vmfvc" vd vcs) (:doc "Move a VFPU control register to a single")
  (let ((k (logand vcs #x7F)))
    (setf (vfr vd) (if (< k 16) (vfc k) 0))))
(defmips vmtvc (:only :allegrex) (:asm "vmtvc" vcd vs) (:doc "Move a single to a VFPU control register")
  (let ((k (logand vcd #x7F)))
    (when (< k 16) (vfpu-ctrl-write cpu k (vfr vs)))))

;; VSYNC (VNOP and VFLUSH among its codes): nothing a program reads changes
(defmips vsync (:only :allegrex) (:asm "vsync" imm) (:doc "VFPU synchronize") nil)

;;; ---- loads and stores (the address rs + 4 * offset; a load writes every lane whatever the D
;;; prefix's mask, and leaves the prefixes pending [PPSSPP] WriteLoadedVector, cpu/vfpu/prefix_load)

(defmacro vfpu-addr () '(wrap 32 (+ (reg gpr rs) (* 4 (sext 14 voffset)))))

(defmips lv.s (:only :allegrex) (:asm "lv.s" vml (simm voffset) rs vmh) (:doc "Load a single")
  (let ((a (vfpu-addr)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :load)
        (setf (vfr (logior vml (ash vmh 5))) (mem 32 a)))))
(defmips sv.s (:only :allegrex) (:asm "sv.s" vml (simm voffset) rs vmh) (:doc "Store a single")
  (let ((a (vfpu-addr)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :store)
        (set-mem 32 a (vfr (logior vml (ash vmh 5)))))))
(defmips lv.q (:only :allegrex) (:asm "lv.q" vnl (simm voffset) rs vnh) (:doc "Load a quad, 16-byte aligned")
  (let ((a (vfpu-addr)) (v (logior vnl (ash vnh 5))))
    (if (/= (wrap 4 a) 0)
        (raise :address-error :access :load)
        (dotimes (i 4) (setf (vfr (vfpu-lane v 4 i)) (mem 32 (+ a (* 4 i))))))))
(defmips sv.q (:only :allegrex) (:asm "sv.q" vnl (simm voffset) rs vnh vrwb) (:doc "Store a quad, 16-byte aligned")
  (let ((a (vfpu-addr)) (v (logior vnl (ash vnh 5))))
    (if (/= (wrap 4 a) 0)
        (raise :address-error :access :store)
        (dotimes (i 4) (set-mem 32 (+ a (* 4 i)) (vfr (vfpu-lane v 4 i)))))))
;; LVL.Q: the words from the quad's start up to A into the vector's last lanes (A's word last);
;; LVR.Q: the words from A to the quad's end into its first lanes [PPSSPP] Int_SVQ
(defmips lvl.q (:only :allegrex) (:asm "lvl.q" vnl (simm voffset) rs vnh) (:doc "Load Quad Left")
  (let* ((a (vfpu-addr)) (v (logior vnl (ash vnh 5))) (k (ldb (byte 2 2) a)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :load)
        (dotimes (i 4) (when (<= i k) (setf (vfr (vfpu-lane v 4 (- 3 i))) (mem 32 (- a (* 4 i)))))))))
(defmips lvr.q (:only :allegrex) (:asm "lvr.q" vnl (simm voffset) rs vnh) (:doc "Load Quad Right")
  (let* ((a (vfpu-addr)) (v (logior vnl (ash vnh 5))) (k (ldb (byte 2 2) a)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :load)
        (dotimes (i 4) (when (<= i (- 3 k)) (setf (vfr (vfpu-lane v 4 i)) (mem 32 (+ a (* 4 i)))))))))
(defmips svl.q (:only :allegrex) (:asm "svl.q" vnl (simm voffset) rs vnh) (:doc "Store Quad Left")
  (let* ((a (vfpu-addr)) (v (logior vnl (ash vnh 5))) (k (ldb (byte 2 2) a)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :store)
        (dotimes (i 4) (when (<= i k) (set-mem 32 (- a (* 4 i)) (vfr (vfpu-lane v 4 (- 3 i)))))))))
(defmips svr.q (:only :allegrex) (:asm "svr.q" vnl (simm voffset) rs vnh) (:doc "Store Quad Right")
  (let* ((a (vfpu-addr)) (v (logior vnl (ash vnh 5))) (k (ldb (byte 2 2) a)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :store)
        (dotimes (i 4) (when (<= i (- 3 k)) (set-mem 32 (+ a (* 4 i)) (vfr (vfpu-lane v 4 i))))))))

;;; ---- arithmetic ------------------------------------------------------------------------

;; OP of A and B as the VFPU computes it (header)
(defmacro vfpu-ieee (op a b)
  (let ((x (gensym "X")) (y (gensym "Y")) (z (gensym "Z")))
    `(let* ((,x (fdaz :f32 ,a)) (,y (fdaz :f32 ,b)) (,z (fftz :f32 (,op :f32 :rne ,x ,y))))
       (if (fnan-p :f32 ,z) (logior (logand (logxor ,x ,y) #x80000000) #x7F800001) ,z))))

;; VADD VSUB VMUL: each lane through the S and T prefixes, a swizzle past the last lane a zero
;; [PPSSPP] Int_VecDo3
(defmacro vfpu-do3 (op n)
  `(let ((sp (vfc 0)) (tp (vfc 1)))
     (vfpu-lanes ,n (i) (if (or (vfpu-past sp ,n i) (vfpu-past tp ,n i))
                            0
                            (vfpu-ieee ,op (vfpu-src cpu sp vs ,n i) (vfpu-src cpu tp vt ,n i))))))
(defvfpu vadd (:s :p :t :q) (vd vs vt) "Vector Add" (vfpu-do3 fadd %n))
(defvfpu vsub (:s :p :t :q) (vd vs vt) "Vector Subtract" (vfpu-do3 fsub %n))
(defvfpu vmul (:s :p :t :q) (vd vs vt) "Vector Multiply" (vfpu-do3 fmul %n))

;; a prefix that makes every lane a constant (ONES: lane i one, else zero), its negations kept
(defun vfpu-const-lane (cpu ones i)
  (declare (type mips cpu) (type (unsigned-byte 8) ones i))
  (let ((c (if (logbitp i ones) #x3F800000 0)))
    (if (= (ldb (byte 1 (+ 16 i)) (aref (mips-vfc cpu) 0)) 1) (logxor c #x80000000) c)))

;; VMOV VABS VNEG: the S prefix, its magnitude or negation forced on every lane [PPSSPP] Int_VV2Op
(defvfpu vmov (:s :p :t :q) (vd vs) "Vector Move"
  (let ((sp (vfc 0))) (vfpu-lanes %n (i) (vfpu-src cpu sp vs %n i))))
(defvfpu vabs (:s :p :t :q) (vd vs) "Vector Absolute Value"
  (let ((sp (logior (vfc 0) #xF00))) (vfpu-lanes %n (i) (vfpu-src cpu sp vs %n i))))
(defvfpu vneg (:s :p :t :q) (vd vs) "Vector Negate"
  (let ((sp (logior (vfc 0) #xF0000))) (vfpu-lanes %n (i) (vfpu-src cpu sp vs %n i))))
;; VSAT0 to [0, 1] (a value up to 0 a +0), VSAT1 to [-1, 1]; a NaN kept; VSAT1's D prefix only masks
(defvfpu vsat0 (:s :p :t :q) (vd vs) "Vector Saturate to [0, 1]"
  (let ((sp (vfc 0)))
    (vfpu-lanes %n (i) (let ((x (vfpu-src cpu sp vs %n i)))
                         (cond ((= (fle :f32 x 0) 1) 0) ((= (flt :f32 #x3F800000 x) 1) #x3F800000) (t x))))))
(defvfpu vsat1 (:s :p :t :q) (vd vs) "Vector Saturate to [-1, 1]"
  (let ((sp (vfc 0)))
    (setf (vfc 2) (logand (vfc 2) #xF00))
    (vfpu-lanes %n (i) (let ((x (vfpu-src cpu sp vs %n i)))
                         (cond ((= (flt :f32 x #xBF800000) 1) #xBF800000)
                               ((= (flt :f32 #x3F800000 x) 1) #x3F800000) (t x))))))
;; VZERO VONE VIDT: constants through the S prefix's negations [PPSSPP] Int_VVectorInit, Int_Vidt
(defvfpu vzero (:s :p :t :q) (vd) "Vector Zero" (vfpu-lanes %n (i) (vfpu-const-lane cpu 0 i)))
(defvfpu vone (:s :p :t :q) (vd) "Vector One" (vfpu-lanes %n (i) (vfpu-const-lane cpu 15 i)))
;; VIDT: a row of the identity, its one in the lane vd's column names (of the pair: its low bit)
(defvfpu vidt (:p :q) (vd) "Vector Identity"
  (let ((ones (ash 1 (logand vd (if (= %n 2) 1 3)))))
    (vfpu-lanes %n (i) (vfpu-const-lane cpu ones i))))

;; the "last lane" instructions (VDIV, VRCP, VSIN ...) compute lanes 0 to N-2 with no prefix, and lane
;; N-1 through the prefixes' lane 0 as if it were a single: X its value through PFX's lane 0, a swizzle
;; other than x giving a zero result (VFPU-PAST1); the D prefix's lane 0 masks and saturates it, the
;; other lanes are written as they are [PPSSPP] LastLaneSwizzleInvalid, Int_VecDo3 (cpu/vfpu/prefix_sat)
(defun vfpu-src1 (pfx x)
  (declare (type (unsigned-byte 32) pfx x))
  (let* ((abs (ldb (byte 1 8) pfx))
         (v (if (= (ldb (byte 1 12) pfx) 1)
                (vfpu-pfx-const (+ (ldb (byte 2 0) pfx) (* 4 abs)))
                (if (= abs 1) (logand x #x7FFFFFFF) x))))
    (if (= (ldb (byte 1 16) pfx) 1) (logxor v #x80000000) v)))
(defun vfpu-past1 (pfx)
  (declare (type (unsigned-byte 32) pfx))
  (and (= (ldb (byte 1 12) pfx) 0) (/= (ldb (byte 2 0) pfx) 0)))
(defun vfpu-dst-last (cpu reg n v)
  (declare (type mips cpu) (type (unsigned-byte 8) reg n) (type (unsigned-byte 32) v))
  (let ((dp (aref (mips-vfc cpu) 2)))
    (when (= (ldb (byte 1 8) dp) 0)
      (setf (aref (mips-vfr cpu) (vfpu-lane reg n (- n 1))) (vfpu-sat dp 0 v)))
    nil))

;; (vfpu-last N (X Y) EXPR): EXPR of each lane's X (vs) and Y (vt) (no Y: one operand), the last lane's
;; through the prefixes as above; all computed before any is written
(defmacro vfpu-last (n (x &optional y) expr)
  (let ((vars (loop for k below n collect (gensym "L"))))
    `(let (,@(loop for v in vars for k from 0
                   collect `(,v ,(if (< k (- n 1))
                                     `(let ((,x (vfr (vfpu-lane vs ,n ,k)))
                                            ,@(when y `((,y (vfr (vfpu-lane vt ,n ,k))))))
                                        ,expr)
                                     `(if (or (vfpu-past1 (vfc 0)) ,@(when y '((vfpu-past1 (vfc 1)))))
                                          0
                                          (let ((,x (vfpu-src1 (vfc 0) (vfr (vfpu-lane vs ,n ,k))))
                                                ,@(when y `((,y (vfpu-src1 (vfc 1) (vfr (vfpu-lane vt ,n ,k)))))))
                                            ,expr))))))
       ,@(loop for v in (butlast vars) for k from 0
               collect `(setf (vfr (vfpu-lane vd ,n ,k)) ,v))
       (vfpu-dst-last cpu vd ,n ,(car (last vars)))
       (vfpu-eat cpu))))

(defvfpu vdiv (:s :p :t :q) (vd vs vt) "Vector Divide" (vfpu-last %n (x y) (vfpu-ieee fdiv x y)))

;;; ---- the dot product ------------------------------------------------------------------

;; VDOT's sum of four products, as the console computes it ([PPSSPP] vfpu_dot_reference, "assumed
;; bitwise-exact to PSP output on all inputs", issue 21070): each product of the significands kept to
;; two bits past the single's, rounded to odd; the four aligned on the largest exponent by truncation
;; and summed exactly; the two extra bits truncated, the sum rounded to 24 bits, nearest even.
;; Denormal operands are zeros, a denormal result a zero; a NaN operand, infinity times zero or
;; infinities of both signs give 7F800001h; otherwise an infinite product gives that infinity.
(defmacro define-vfpu-dot ()
  (let ((as (loop for k below 4 collect (intern (format nil "A~D" k) :isa.mips)))
        (bs (loop for k below 4 collect (intern (format nil "B~D" k) :isa.mips)))
        (ss (loop for k below 4 collect (intern (format nil "S~D" k) :isa.mips)))
        (es (loop for k below 4 collect (intern (format nil "E~D" k) :isa.mips)))
        (ps (loop for k below 4 collect (intern (format nil "P~D" k) :isa.mips))))
    `(defun vfpu-dot (,@as ,@bs)
       (declare (type (unsigned-byte 32) ,@as ,@bs))
       (block vfpu-dot
         (let ((inf 0) (ehi -254) (val 0) ,@(loop for v in (append ss es ps) collect `(,v 0)))
           (declare (type (signed-byte 32) inf ehi val ,@es) (type (unsigned-byte 32) ,@ps)
                    (type (unsigned-byte 1) ,@ss))
           ,@(loop for a in as for b in bs for s in ss for e in es for p in ps
                   collect `(let* ((ex (ldb (byte 8 23) ,a)) (ey (ldb (byte 8 23) ,b))
                                   (mx (ldb (byte 23 0) ,a)) (my (ldb (byte 23 0) ,b))
                                   (sgn (if (= (ldb (byte 1 31) (logxor ,a ,b)) 1) -1 1)))
                              (when (or (= ex 255) (= ey 255))
                                (when (or (and (= ex 255) (/= mx 0)) (and (= ey 255) (/= my 0))
                                          (and (= ex 255) (= ey 0)) (and (= ey 255) (= ex 0))
                                          (and (/= inf 0) (/= inf sgn)))
                                  (return-from vfpu-dot #x7F800001))
                                (setq inf sgn))
                              (let ((v (* (+ #x800000 mx) (+ #x800000 my))))
                                (setq ,s (ldb (byte 1 31) (logxor ,a ,b))
                                      ,e (- (+ ex ey) 254)
                                      ,p (logior (ash v -21) (if (/= (ldb (byte 21 0) v) 0) 1 0)))
                                (when (or (= ex 0) (= ey 0)) (setq ,e -254 ,p 0))
                                (when (> ,e ehi) (setq ehi ,e)))))
           (when (/= inf 0) (return-from vfpu-dot (if (< inf 0) #xFF800000 #x7F800000)))
           ,@(loop for s in ss for e in es for p in ps
                   collect `(let ((v (ash ,p (- (min 28 (- ehi ,e))))))
                              (setq val (if (= ,s 1) (- val v) (+ val v)))))
           (let ((m (ash (abs val) -2)))
             (if (/= m 0)
                 (let ((shift (- 8 (- 32 (integer-length m)))))
                   (setq ehi (+ ehi shift))
                   (when (> shift 0)
                     (let ((r (ash 1 (- shift 1))))
                       (setq m (+ (ash m (- shift))
                                  (if (> (+ (logand m (- (* 2 r) 1)) (logand (ash m (- shift)) 1)) r) 1 0)))
                       (when (>= m #x1000000) (setq m (ash m -1) ehi (+ ehi 1)))))
                   (when (< shift 0) (setq m (ash m (- shift)))))
                 (setq ehi -128))
             (when (<= ehi -127) (setq ehi -127 m 0))
             (when (>= ehi 128) (setq ehi 128 m 0))
             (logior (if (< val 0) #x80000000 0) (ash (+ ehi 127) 23) (logand m #x7FFFFF))))))))
(define-vfpu-dot)

;; the single result of a dot product: the D prefix's lane 0
(defmacro vfpu-single-out (v) `(progn (vfpu-dst cpu vd 1 0 ,v) (vfpu-eat cpu)))

;; VDOT: the prefixes act on four lanes, the lanes past the vector zeros [PPSSPP] Int_VDot
(defvfpu vdot (:p :t :q) (vd vs vt) "Vector Dot Product"
  (let ((sp (vfc 0)) (tp (vfc 1)))
    (vfpu-single-out (vfpu-dot (vfpu-src cpu sp vs %n 0) (vfpu-src cpu sp vs %n 1)
                               (vfpu-src cpu sp vs %n 2) (vfpu-src cpu sp vs %n 3)
                               (vfpu-src cpu tp vt %n 0) (vfpu-src cpu tp vt %n 1)
                               (vfpu-src cpu tp vt %n 2) (vfpu-src cpu tp vt %n 3)))))
;; VHDP: VDOT with vs's last lane the constant one (through its prefix's negation; its abs bit picks
;; 1/3) [PPSSPP] Int_VHdp
(defvfpu vhdp (:p :t :q) (vd vs vt) "Vector Homogeneous Dot Product"
  (let* ((sp (logior (logand (vfc 0) (lognot (ash 3 (* 2 (- %n 1))))) (ash 1 (* 2 (- %n 1))) (ash 1 (+ 12 (- %n 1)))))
         (tp (vfc 1)))
    (vfpu-single-out (vfpu-dot (vfpu-src cpu sp vs %n 0) (vfpu-src cpu sp vs %n 1)
                               (vfpu-src cpu sp vs %n 2) (vfpu-src cpu sp vs %n 3)
                               (vfpu-src cpu tp vt %n 0) (vfpu-src cpu tp vt %n 1)
                               (vfpu-src cpu tp vt %n 2) (vfpu-src cpu tp vt %n 3)))))
;; VSCL: each lane of vs times the single vt; the T prefix keeps its abs, negation and constants on every
;; lane, its swizzle forced to vt [PPSSPP] Int_VScl
(defvfpu vscl (:p :t :q) (vd vs vt) "Vector Scale"
  (let ((sp (vfc 0)) (tp (vfc 1)) (tl (ldb (byte 2 5) vt)))
    (vfpu-lanes %n (i)
      (vfpu-ieee fmul (vfpu-src cpu sp vs %n i)
                 (let* ((abs (ldb (byte 1 (+ 8 i)) tp))
                        (v (if (= (ldb (byte 1 (+ 12 i)) tp) 1)
                               (vfpu-pfx-const (+ tl (* 4 abs)))
                               (let ((x (vfr vt))) (if (= abs 1) (logand x #x7FFFFFFF) x)))))
                   (if (= (ldb (byte 1 (+ 16 i)) tp) 1) (logxor v #x80000000) v))))))

;;; ---- compares, minimum and maximum, the condition codes ------------------------------

;; VCMP: CC bit i the condition of lane i, bit 4 any of them, bit 5 all; the bits of the lanes past
;; the vector kept [PPSSPP] Int_Vcmp; conditions FL EQ LT LE TR NE GE GT EZ EN EI ES NZ NN NI NS
(defun vfpu-cond (c s v)
  (declare (type (unsigned-byte 8) c) (type (unsigned-byte 32) s v))
  (case c
    (0 0) (1 (feq :f32 s v)) (2 (flt :f32 s v)) (3 (fle :f32 s v))
    (4 1) (5 (- 1 (feq :f32 s v))) (6 (fle :f32 v s)) (7 (flt :f32 v s))
    (8 (if (fzero-p :f32 s) 1 0)) (9 (if (fnan-p :f32 s) 1 0)) (10 (if (finf-p :f32 s) 1 0))
    (11 (if (or (fnan-p :f32 s) (finf-p :f32 s)) 1 0))
    (12 (if (fzero-p :f32 s) 0 1)) (13 (if (fnan-p :f32 s) 0 1)) (14 (if (finf-p :f32 s) 0 1))
    (t (if (or (fnan-p :f32 s) (finf-p :f32 s)) 0 1))))
(defvfpu vcmp (:s :p :t :q) (vcc vs vt) "Vector Compare"
  (let ((sp (vfc 0)) (tp (vfc 1)) (cc 0) (any 0) (all 1))
    (dotimes (i %n)
      (let ((c (vfpu-cond vcc (vfpu-src cpu sp vs %n i) (vfpu-src cpu tp vt %n i))))
        (setq cc (logior cc (ash c i)) any (logior any c) all (logand all c))))
    (setf (vfc 3) (logior (logand (vfc 3) (lognot (+ #x30 (- (ash 1 %n) 1))) #x3F)
                          cc (ash any 4) (ash all 5)))
    (vfpu-eat cpu)))

;; BVF, BVT (and their likely forms): branch on CC bit vbcond clear or set
(defmips bvf (:only :allegrex) (:asm "bvf" vbcond (b-rel offset)) (:doc "Branch on VFPU False")
  (when (= (ldb (byte 1 vbcond) (vfc 3)) 0) (branch-to (branch-target offset))))
(defmips bvt (:only :allegrex) (:asm "bvt" vbcond (b-rel offset)) (:doc "Branch on VFPU True")
  (when (= (ldb (byte 1 vbcond) (vfc 3)) 1) (branch-to (branch-target offset))))
(defmips bvfl (:only :allegrex) (:asm "bvfl" vbcond (b-rel offset)) (:doc "Branch on VFPU False Likely")
  (if (= (ldb (byte 1 vbcond) (vfc 3)) 0) (branch-to (branch-target offset)) (nullify)))
(defmips bvtl (:only :allegrex) (:asm "bvtl" vbcond (b-rel offset)) (:doc "Branch on VFPU True Likely")
  (if (= (ldb (byte 1 vbcond) (vfc 3)) 1) (branch-to (branch-target offset)) (nullify)))

;; VMIN VMAX: ordered as integers with zeros and denormals equal, -NaN < -inf < finite < inf < NaN; a
;; tie gives vt's [PPSSPP] vfpu_minmax_key (cpu/vfpu/minmax_tie)
(defun vfpu-key (x)
  (declare (type (unsigned-byte 32) x))
  (if (= (ldb (byte 8 23) x) 0)
      0
      (sext 32 (if (logbitp 31 x) (logxor x #x7FFFFFFF) x))))
(defvfpu vmin (:s :p :t :q) (vd vs vt) "Vector Minimum"
  (let ((sp (vfc 0)) (tp (vfc 1)))
    (vfpu-lanes %n (i) (if (or (vfpu-past sp %n i) (vfpu-past tp %n i))
                           0
                           (let ((a (vfpu-src cpu sp vs %n i)) (b (vfpu-src cpu tp vt %n i)))
                             (if (< (vfpu-key a) (vfpu-key b)) a b))))))
(defvfpu vmax (:s :p :t :q) (vd vs vt) "Vector Maximum"
  (let ((sp (vfc 0)) (tp (vfc 1)))
    (vfpu-lanes %n (i) (if (or (vfpu-past sp %n i) (vfpu-past tp %n i))
                           0
                           (let ((a (vfpu-src cpu sp vs %n i)) (b (vfpu-src cpu tp vt %n i)))
                             (if (> (vfpu-key a) (vfpu-key b)) a b))))))
(defmacro vfpu-ge (fmt a b) `(fle ,fmt ,b ,a))
;; VSGE VSLT: 1 or 0 (0 with a NaN), the D prefix's mask only [PPSSPP] Int_Vsge, Int_Vslt
(defmacro vfpu-set (test n)
  `(let ((sp (vfc 0)) (tp (vfc 1)))
     (setf (vfc 2) (logand (vfc 2) #xF00))
     (vfpu-lanes ,n (i) (if (or (vfpu-past sp ,n i) (vfpu-past tp ,n i))
                            0
                            (if (= (,test :f32 (vfpu-src cpu sp vs ,n i) (vfpu-src cpu tp vt ,n i)) 1)
                                #x3F800000 0)))))
(defvfpu vsge (:s :p :t :q) (vd vs vt) "Vector Set on Greater or Equal" (vfpu-set vfpu-ge %n))
(defvfpu vslt (:s :p :t :q) (vd vs vt) "Vector Set on Less Than" (vfpu-set flt %n))
;; VSCMP: the sign of vs - vt as -1, 0, 1, a NaN ordered as VMIN orders it [PPSSPP] Int_Vscmp
(defvfpu vscmp (:s :p :t :q) (vd vs vt) "Vector Sign of Compare"
  (let ((sp (vfc 0)) (tp (vfc 1)))
    (vfpu-lanes %n (i)
      (if (or (vfpu-past sp %n i) (vfpu-past tp %n i))
          0
          (let* ((a (vfpu-src cpu sp vs %n i)) (b (vfpu-src cpu tp vt %n i)) (d (fsub :f32 :rne a b)))
            (if (fnan-p :f32 d)
                (let ((ka (if (logbitp 31 a) (- (logand a #x7FFFFFFF)) (logand a #x7FFFFFFF)))
                      (kb (if (logbitp 31 b) (- (logand b #x7FFFFFFF)) (logand b #x7FFFFFFF))))
                  (cond ((> ka kb) #x3F800000) ((< ka kb) #xBF800000) (t 0)))
                (cond ((= (flt :f32 0 d) 1) #x3F800000) ((= (flt :f32 d 0) 1) #xBF800000) (t 0))))))))
;; VSGN: the sign of each lane as -1, 0 (a zero or denormal) or 1; a NaN's own sign counts [PPSSPP]
;; Int_Vsgn (cpu/vfpu/specials). The T prefix's abs and negation move the compare to 3 or -3
;; *(not described: vsgn with a T prefix is refused)*.
(defvfpu vsgn (:s :p :t :q) (vd vs) "Vector Sign"
  (if (/= (vfc 1) #xE4)
      (alx-refuse +alx-why-vfpu+)
      (let ((sp (vfc 0)))
        (vfpu-lanes %n (i) (let ((x (vfpu-src cpu sp vs %n i)))
                             (cond ((= (ldb (byte 8 23) x) 0) 0) ((logbitp 31 x) #xBF800000) (t #x3F800000)))))))

;; VCMOVT VCMOVF: vd, read through the T prefix, takes vs's lane where CC bit vmcond is set (clear);
;; vmcond 6 takes each lane's own bit, 7 a bit always clear [PPSSPP] Int_Vcmov (cpu/vfpu/undefined)
(defmacro vfpu-cmov (want n)
  `(let ((sp (vfc 0)) (tp (vfc 1)) (cc (vfc 3)))
     (vfpu-lanes ,n (i)
       (if (= (if (= vmcond 6) (ldb (byte 1 i) cc) (if (= vmcond 7) 0 (ldb (byte 1 vmcond) cc))) ,want)
           (vfpu-src cpu sp vs ,n i)
           (vfpu-src cpu tp vd ,n i)))))
(defvfpu vcmovt (:s :p :t :q) (vd vs vmcond) "Vector Conditional Move on True" (vfpu-cmov 1 %n))
(defvfpu vcmovf (:s :p :t :q) (vd vs vmcond) "Vector Conditional Move on False" (vfpu-cmov 0 %n))

;;; ---- constants and conversions --------------------------------------------------------

;; VCST: a constant on every lane, through the D prefix [PPSSPP] cst_constants ("verified on real PSP"):
;; 0, FLT_MAX, sqrt 2, sqrt 1/2, 2/sqrt pi, 2/pi, 1/pi, pi/4, pi/2, pi, e, log2 e, log10 e, ln 2, ln 10,
;; 2 pi, pi/6, log10 2, log2 10, sqrt 3/2, then zeros (the singles C's float expressions give)
(defun vfpu-cst (k)
  (declare (type (unsigned-byte 8) k))
  (case k
    (1 #x7F7FFFFF) (2 #x3FB504F3) (3 #x3F3504F3) (4 #x3F906EBA) (5 #x3F22F983) (6 #x3EA2F983)
    (7 #x3F490FDB) (8 #x3FC90FDB) (9 #x40490FDB) (10 #x402DF854) (11 #x3FB8AA3B) (12 #x3EDE5BD9)
    (13 #x3F317218) (14 #x40135D8E) (15 #x40C90FDB) (16 #x3F060A92) (17 #x3E9A209B) (18 #x40549A78)
    (19 #x3F5DB3D7) (t 0)))
(defvfpu vcst (:s :p :t :q) (vd vconst) "Vector Constant"
  (let ((c (vfpu-cst vconst))) (vfpu-lanes %n (i) c)))

;; VF2IN VF2IZ VF2IU VF2ID: lane times 2^vscale to a word, rounded to nearest even, toward zero, up,
;; down; saturated; a NaN 7FFFFFFFh; the D prefix's mask only [PPSSPP] Int_Vf2i
(defmacro vfpu-f2i (rm n)
  `(let ((sp (vfc 0)) (k (ash (+ 127 vscale) 23)))
     (setf (vfc 2) (logand (vfc 2) #xF00))
     (vfpu-lanes ,n (i) (let ((x (vfpu-src cpu sp vs ,n i)))
                          (if (fnan-p :f32 x)
                              #x7FFFFFFF
                              (wrap 32 (fcvt-to-int :f32 ,rm (fmul :f32 :rne x k) #x-80000000 #x7FFFFFFF)))))))
(defvfpu vf2in (:s :p :t :q) (vd vs vscale) "Vector Float to Integer, Nearest" (vfpu-f2i :rne %n))
(defvfpu vf2iz (:s :p :t :q) (vd vs vscale) "Vector Float to Integer, toward Zero" (vfpu-f2i :rtz %n))
(defvfpu vf2iu (:s :p :t :q) (vd vs vscale) "Vector Float to Integer, Up" (vfpu-f2i :rup %n))
(defvfpu vf2id (:s :p :t :q) (vd vs vscale) "Vector Float to Integer, Down" (vfpu-f2i :rdn %n))
;; VI2F: the signed word, rounded to a single, times 2^-vscale [PPSSPP] Int_Vi2f
(defvfpu vi2f (:s :p :t :q) (vd vs vscale) "Vector Integer to Float"
  (let ((sp (vfc 0)) (k (ash (- 127 vscale) 23)))
    (vfpu-lanes %n (i) (fmul :f32 :rne (int-to-f :f32 :rne (sext 32 (vfpu-src cpu sp vs %n i))) k))))
;; VIIM: the signed immediate as a single; VFIM: the half-precision immediate, denormal halves zeros, an
;; infinity or NaN's significand kept unshifted [PPSSPP] Int_Viim, vfpu_h2f (cpu/vfpu/vfim)
(defmips viim.s (:only :allegrex) (:asm "viim.s" vt imm) (:doc "Vector Integer Immediate")
  (progn (vfpu-dst cpu vt 1 0 (int-to-f :f32 :rne (sext 16 imm))) (vfpu-eat cpu)))
(defun vfpu-h2f (h)
  (declare (type (unsigned-byte 16) h))
  (let ((s (ash (ldb (byte 1 15) h) 31)) (e (ldb (byte 5 10) h)) (m (ldb (byte 10 0) h)))
    (cond ((= e 0) s)
          ((= e 31) (logior s #x7F800000 m))
          (t (logior s (ash (+ e 112) 23) (ash m 13))))))
(defmips vfim.s (:only :allegrex) (:asm "vfim.s" vt vhfloat) (:doc "Vector Float Immediate")
  (progn (vfpu-dst cpu vt 1 0 (vfpu-h2f vhfloat)) (vfpu-eat cpu)))

;;; ---- matrices (vs, vt, vd of side %N: row r, column c is VFPU-MLANE) ------------------
;;; A matrix instruction takes its prefixes on its last row alone, each its own way [PPSSPP]
;;; Int_Vmmul ... : not described yet, refused while a prefix is set (+alx-why-vfpu-pfx+).

(defmacro vfpu-plain (&body body)
  `(if (or (/= (vfc 0) #xE4) (/= (vfc 1) #xE4) (/= (vfc 2) 0))
       (alx-refuse +alx-why-vfpu-pfx+)
       (progn ,@body)))
;; (vfpu-mtx N (R C) EXPR): every element computed, then written to vd
(defmacro vfpu-mtx (n (r c) expr)
  (let ((cells (loop for rr below n append (loop for cc below n collect (list rr cc (gensym "M"))))))
    `(let (,@(loop for (rr cc v) in cells collect `(,v ,(subst cc c (subst rr r expr)))))
       ,@(loop for (rr cc v) in cells collect `(setf (vfr (vfpu-mlane vd ,n ,rr ,cc)) ,v)))))
(defmacro vfpu-m (reg n r c) (if (and (integerp r) (>= r n)) 0 `(vfr (vfpu-mlane ,reg ,n ,r ,c))))

;; VMMUL: element (r, c) the dot product of column r of vs and column c of vt [PPSSPP] Int_Vmmul
(defvfpu vmmul (:p :t :q) (vd vs vt) "Matrix Multiply"
  (vfpu-plain (vfpu-mtx %n (r c) (vfpu-dot (vfpu-m vs %n 0 r) (vfpu-m vs %n 1 r) (vfpu-m vs %n 2 r) (vfpu-m vs %n 3 r)
                                           (vfpu-m vt %n 0 c) (vfpu-m vt %n 1 c) (vfpu-m vt %n 2 c) (vfpu-m vt %n 3 c)))))
;; VMSCL: every element times the single vt
(defvfpu vmscl (:p :t :q) (vd vs vt) "Matrix Scale"
  (vfpu-plain (let ((k (vfr vt))) (vfpu-mtx %n (r c) (vfpu-ieee fmul (vfpu-m vs %n r c) k)))))
(defvfpu vmmov (:p :t :q) (vd vs) "Matrix Move" (vfpu-plain (vfpu-mtx %n (r c) (vfpu-m vs %n r c))))
(defvfpu vmidt (:p :t :q) (vd) "Matrix Identity" (vfpu-plain (vfpu-mtx %n (r c) (if (= r c) #x3F800000 0))))
(defvfpu vmzero (:p :t :q) (vd) "Matrix Zero" (vfpu-plain (vfpu-mtx %n (r c) 0)))
(defvfpu vmone (:p :t :q) (vd) "Matrix One" (vfpu-plain (vfpu-mtx %n (r c) #x3F800000)))

;; VTFMn: lane i of vd (n lanes) the dot product of column i of the side-n matrix vs and the vector
;; vt; VHTFMn the same with vt one lane shorter and a one in its place [PPSSPP] Int_Vtfm
(defmacro define-vfpu-tfm (name side lanes homogeneous)
  (let ((full (intern (format nil "~A~D.~A" name side (case side (2 "P") (3 "T") (t "Q"))) :isa.mips)))
    `(defmips ,full (:only :allegrex) (:asm ,(string-downcase (symbol-name full)) vd vs vt)
       (:doc ,(if homogeneous "Homogeneous Transform Vector by Matrix" "Transform Vector by Matrix"))
       (vfpu-plain
        (let (,@(loop for i below side collect
                      `(,(intern (format nil "D~D" i) :isa.mips)
                        (vfpu-dot ,@(loop for k below 4 collect `(vfpu-m vs ,side ,k ,i))
                                  ,@(loop for k below 4 collect
                                          (cond ((< k lanes) `(vfr (vfpu-lane vt ,lanes ,k)))
                                                ((and homogeneous (= k (- side 1))) #x3F800000)
                                                (t 0)))))))
          ,@(loop for i below side collect `(setf (vfr (vfpu-lane vd ,side ,i)) ,(intern (format nil "D~D" i) :isa.mips))))))))
(define-vfpu-tfm vtfm 2 2 nil)
(define-vfpu-tfm vtfm 3 3 nil)
(define-vfpu-tfm vtfm 4 4 nil)
(define-vfpu-tfm vhtfm 2 1 t)
(define-vfpu-tfm vhtfm 3 2 t)
(define-vfpu-tfm vhtfm 4 3 t)

;;; ---- not described yet ------------------------------------------------------------------
;;; Every other VFPU instruction of the table is refused by name (+alx-why-vfpu-todo+): the functions
;;; (VRCP VRSQ VSIN VCOS VEXP2 VLOG2 VSQRT VASIN VNRCP VNSIN VREXP2) and their measured tables, the
;;; random generator, the colour and half-float conversions, the sorts and butterflies, VCRS VCRSP
;;; VQMUL VDET VROT, VLGB VWBN VSBN VSBZ.

(defmacro define-vfpu-undescribed ()
  (let ((have (mapcar #'insn-name (isa-insn-list 'allegrex))))
    `(progn
       ,@(loop for name in (remove-duplicates (mapcar #'first (mips-encodings :allegrex)))
               unless (member name have)
                 collect `(defmips ,name (:only :allegrex) (:doc "(not described yet)")
                            (alx-refuse +alx-why-vfpu-todo+))))))
(define-vfpu-undescribed)
