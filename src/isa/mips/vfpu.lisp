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
;;;; 7 REV (7772CEABh, set at a reset: [PPSSPP] MIPS.cpp, [PSPAUTOTESTS]
;;;; cpu/vfpu/undefined), 8 to 15 the random generator's state.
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
;;;; a product or a quotient whose exact value is below FLT_MIN -
;;;; FLT_TRUE_MIN/4 included, though it rounds to FLT_MIN ([PPSSPP] vfpu_mul,
;;;; vfpu_div, "assumed to be bitwise-exact to PSP", issue 21070;
;;;; [PSPAUTOTESTS] cpu/vfpu/fcr31: 80FFFFFFh * 1/2 is 80000000h). A NaN result, a NaN operand's included, is 7F800001h: of a
;;;; product or a quotient with the operands' signs' xor [PPSSPP], of a sum
;;;; (VADD, VSUB, and VOCP, VSOCP, VBFY1, VBFY2 built on them) positive
;;;; ([PSPAUTOTESTS] cpu/vfpu/nan_gen: inf + -inf; cpu/vfpu/specials: the
;;;; sums of 7FBFFFFFh and FFBFFFFFh). VDOT's sum is its own (VFPU-DOT).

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

;; PFX with the bits of REMOVE cleared and those of ADD set
(defmacro vfpu-rw (pfx remove add) `(logior (logand ,pfx ,(logand (lognot remove) #xFFFFFFFF)) ,add))
;; is lane I's swizzle in PFX past the N-lane vector (a zero result) [PPSSPP] RetainInvalidSwizzleST
(defun vfpu-past (pfx n i)
  (declare (type (unsigned-byte 32) pfx) (type (unsigned-byte 8) n i))
  (and (= (ldb (byte 1 (+ 12 i)) pfx) 0) (>= (ldb (byte 2 (* 2 i)) pfx) n)))

;; VDOT's sum of the N-lane vs and vt through the prefixes SP and TP (S's lanes in NEG negated): a lane
;; whose swizzle is past the vector on either side takes no part, a constant does ([PSPAUTOTESTS]
;; cpu/vfpu/prefix_lanes: S [x,y,z,3] T [x,y,z,1/2] adds 3/2 to a .t dot; cpu/vfpu/vector: VCRSP.T's z
;; stays finite with an infinity beside a lane past its vectors)
(defmacro vfpu-pdot (n sp tp &optional neg)
  (flet ((lane (pfx reg k)
           (let ((v `(vfpu-src cpu ,pfx ,reg ,n ,k)))
             `(if (or (vfpu-past ,sp ,n ,k) (vfpu-past ,tp ,n ,k))
                  0
                  ,(if (and (eq reg 'vs) (member k neg)) `(logxor ,v #x80000000) v)))))
    `(vfpu-dot ,@(loop for k below 4 collect (lane sp 'vs k)) ,@(loop for k below 4 collect (lane tp 'vt k)))))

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

;; OP of A and B as the VFPU computes it, its NaN by OP's kind (header); a product's or a quotient's
;; result at or below 2^-126 kept only when its exact value, as a double, reaches 2^-126 - 2^-151
;; (380FFFFFF0000000h), a sum's denormal flushed (an exact sum below 2^-126 is a denormal)
(defmacro vfpu-ieee (op a b)
  (let ((x (gensym "X")) (y (gensym "Y")) (z (gensym "Z")))
    `(let* ((,x (fdaz :f32 ,a)) (,y (fdaz :f32 ,b))
            (,z ,(if (member op '(fadd fsub))
                     `(fftz :f32 (,op :f32 :rne ,x ,y))
                     `(let ((r (,op :f32 :rne ,x ,y)))
                        (if (and (<= (logand r #x7FFFFFFF) #x00800000) (/= (logand r #x7FFFFFFF) 0)
                                 (= (flt :f64 (fabs :f64 (,op :f64 :rne (fcvt :f64 :f32 :rne ,x) (fcvt :f64 :f32 :rne ,y)))
                                         #x380FFFFFF0000000)
                                    1))
                            (logand r #x80000000)
                            r)))))
       (if (fnan-p :f32 ,z)
           ,(if (member op '(fadd fsub)) #x7F800001 `(logior (logand (logxor ,x ,y) #x80000000) #x7F800001))
           ,z))))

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
(defvfpu vdot (:s :p :t :q) (vd vs vt) "Vector Dot Product"
  (let ((sp (vfc 0)) (tp (vfc 1)))
    (vfpu-single-out (vfpu-pdot %n sp tp))))
;; VHDP: VDOT with vs's last lane the constant one (through its prefix's negation; its abs bit picks
;; 1/3) [PPSSPP] Int_VHdp
(defvfpu vhdp (:s :p :t :q) (vd vs vt) "Vector Homogeneous Dot Product"
  (let* ((sp (logior (logand (vfc 0) (lognot (ash 3 (* 2 (- %n 1))))) (ash 1 (* 2 (- %n 1))) (ash 1 (+ 12 (- %n 1)))))
         (tp (vfc 1)))
    (vfpu-single-out (vfpu-pdot %n sp tp))))
;; VSCL: each lane of vs times the single vt; the T prefix keeps its abs, negation and constants on every
;; lane, its swizzle forced to vt [PPSSPP] Int_VScl
(defvfpu vscl (:s :p :t :q) (vd vs vt) "Vector Scale"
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
;; the vector kept [PPSSPP] Int_Vcmp; conditions FL EQ LT LE TR NE GE GT EZ EN EI ES NZ NN NI NS, a
;; denormal operand read as a zero of its sign ([PSPAUTOTESTS] cpu/vfpu/specials: EZ of a denormal)
(defun vfpu-cond (c s0 v0)
  (declare (type (unsigned-byte 8) c) (type (unsigned-byte 32) s0 v0))
  (let ((s (fdaz :f32 s0)) (v (fdaz :f32 v0)))
    (case c
      (0 0) (1 (feq :f32 s v)) (2 (flt :f32 s v)) (3 (fle :f32 s v))
      (4 1) (5 (- 1 (feq :f32 s v))) (6 (fle :f32 v s)) (7 (flt :f32 v s))
      (8 (if (fzero-p :f32 s) 1 0)) (9 (if (fnan-p :f32 s) 1 0)) (10 (if (finf-p :f32 s) 1 0))
      (11 (if (or (fnan-p :f32 s) (finf-p :f32 s)) 1 0))
      (12 (if (fzero-p :f32 s) 0 1)) (13 (if (fnan-p :f32 s) 0 1)) (14 (if (finf-p :f32 s) 0 1))
      (t (if (or (fnan-p :f32 s) (finf-p :f32 s)) 0 1)))))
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
;; VSGN: the sign of each lane of s - t as -1, 0 (a zero or denormal) or 1, a NaN s's own sign
;; counting [PPSSPP] Int_Vsgn (cpu/vfpu/specials). t is the T prefix on zeros: its swizzle and
;; constants dropped, its abs giving 3 and its negation -0 or -3, so a lane compares against 0, 3 or
;; -3; a lane of S's swizzle past the vector reads t's lane there ([PPSSPP] Int_Vsgn;
;; [PSPAUTOTESTS] cpu/vfpu/prefix_consume: T [1, 1/2, 3, 0] compares 4.5 with 3)
(defun vfpu-sgn-src (cpu sp tp vs n i)
  (declare (type mips cpu) (type (unsigned-byte 32) sp tp) (type (unsigned-byte 8) vs n i))
  (let ((sw (ldb (byte 2 (* 2 i)) sp)))
    (if (or (= (ldb (byte 1 (+ 12 i)) sp) 1) (< sw n))
        (vfpu-src cpu sp vs n i)
        (let* ((x (vfpu-src cpu tp 0 4 sw)) (v (if (= (ldb (byte 1 (+ 8 i)) sp) 1) (logand x #x7FFFFFFF) x)))
          (if (= (ldb (byte 1 (+ 16 i)) sp) 1) (logxor v #x80000000) v)))))
(defvfpu vsgn (:s :p :t :q) (vd vs) "Vector Sign"
  (let ((sp (vfc 0)) (tp (vfpu-rw (vfc 1) #xFF #xF000)))
    (vfpu-lanes %n (i) (let* ((x (vfpu-sgn-src cpu sp tp vs %n i)) (y (vfpu-src cpu tp 0 4 i))
                              (d (if (fnan-p :f32 x) x (fsub :f32 :rne x y))))
                         (cond ((= (ldb (byte 8 23) d) 0) 0) ((logbitp 31 d) #xBF800000) (t #x3F800000))))))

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
;; down; saturated; a NaN 7FFFFFFFh; the D prefix's mask only [PPSSPP] Int_Vf2i; a denormal lane read
;; as a zero ([PSPAUTOTESTS] cpu/vfpu/fcr31: VF2IU of 2^-127 is 0)
(defmacro vfpu-f2i (rm n)
  `(let ((sp (vfc 0)) (k (ash (+ 127 vscale) 23)))
     (setf (vfc 2) (logand (vfc 2) #xF00))
     (vfpu-lanes ,n (i) (let ((x (fdaz :f32 (vfpu-src cpu sp vs ,n i))))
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
;;; A matrix instruction computes its last element, or its last column, through its prefixes and the
;;; rest without them, each its own way [PPSSPP] Int_Vmmul, Int_Vmscl, Int_Vmmov, Int_VMatrixInit,
;;; Int_Vtfm; the D prefix's mask acts on the last column when vd is written (WriteMatrix).

(defmacro vfpu-m (reg n r c) (if (and (integerp r) (>= r n)) 0 `(vfr (vfpu-mlane ,reg ,n ,r ,c))))
;; row I of column COL of the side-N matrix REG through the S or T prefix PFX (VFPU-SRC's rules)
(defun vfpu-srcm (cpu pfx reg n col i)
  (declare (type mips cpu) (type (unsigned-byte 32) pfx) (type (unsigned-byte 8) reg n col i))
  (let* ((sw (ldb (byte 2 (* 2 i)) pfx)) (abs (ldb (byte 1 (+ 8 i)) pfx))
         (v (if (= (ldb (byte 1 (+ 12 i)) pfx) 1)
                (vfpu-pfx-const (+ sw (* 4 abs)))
                (let ((x (if (< sw n) (aref (mips-vfr cpu) (vfpu-mlane reg n sw col)) 0)))
                  (if (= abs 1) (logand x #x7FFFFFFF) x)))))
    (if (= (ldb (byte 1 (+ 16 i)) pfx) 1) (logxor v #x80000000) v)))
;; write element (R, C) of vd: the last column through the D prefix DP (saturated, masked)
(defun vfpu-mdst (cpu reg n r c v dp)
  (declare (type mips cpu) (type (unsigned-byte 8) reg n r c) (type (unsigned-byte 32) v dp))
  (if (/= c (- n 1))
      (setf (aref (mips-vfr cpu) (vfpu-mlane reg n r c)) v)
      (when (= (ldb (byte 1 (+ 8 r)) dp) 0)
        (setf (aref (mips-vfr cpu) (vfpu-mlane reg n r c)) (vfpu-sat dp r v))))
  nil)
;; (vfpu-mtx N (R C) EXPR DP): every element computed, then written to vd, the last column through DP
(defmacro vfpu-mtx (n (r c) expr dp)
  (let ((cells (loop for rr below n append (loop for cc below n collect (list rr cc (gensym "M"))))))
    `(let ((dp ,dp) ,@(loop for (rr cc v) in cells collect `(,v ,(subst cc c (subst rr r expr)))))
       ,@(loop for (rr cc v) in cells collect `(vfpu-mdst cpu vd ,n ,rr ,cc ,v dp))
       (vfpu-eat cpu))))
;; a D prefix's lane-0 mask and saturation moved to lane N-1 (the instructions that apply it to their
;; last element alone)
(defmacro vfpu-dp-last (n) `(logior (ash (logand (vfc 2) #x100) ,(- n 1)) (ash (logand (vfc 2) 3) ,(* 2 (- n 1)))))

;; VMMUL: element (r, c) the dot product of column r of vs and column c of vt; the last element's
;; through the S and T prefixes [PPSSPP] Int_Vmmul; at .s the singles' product (cpu/vfpu/undefined)
(defvfpu vmmul (:s :p :t :q) (vd vs vt) "Matrix Multiply"
  (vfpu-mtx %n (r c)
            (if (and (= r (- %n 1)) (= c (- %n 1)))
                (vfpu-dot (vfpu-srcm cpu (vfc 0) vs %n r 0) (vfpu-srcm cpu (vfc 0) vs %n r 1)
                          (vfpu-srcm cpu (vfc 0) vs %n r 2) (vfpu-srcm cpu (vfc 0) vs %n r 3)
                          (vfpu-srcm cpu (vfc 1) vt %n c 0) (vfpu-srcm cpu (vfc 1) vt %n c 1)
                          (vfpu-srcm cpu (vfc 1) vt %n c 2) (vfpu-srcm cpu (vfc 1) vt %n c 3))
                (vfpu-dot (vfpu-m vs %n 0 r) (vfpu-m vs %n 1 r) (vfpu-m vs %n 2 r) (vfpu-m vs %n 3 r)
                          (vfpu-m vt %n 0 c) (vfpu-m vt %n 1 c) (vfpu-m vt %n 2 c) (vfpu-m vt %n 3 c)))
            (vfpu-dp-last %n)))
;; VMSCL: every element times the single vt; the last column's through the S prefix, and vt through the
;; T prefix's abs, negation and constants per row [PPSSPP] Int_Vmscl
(defvfpu vmscl (:p :t :q) (vd vs vt) "Matrix Scale"
  (let ((k (vfr vt)) (tp (vfc 1)) (tl (ldb (byte 2 5) vt)))
    (vfpu-mtx %n (r c)
              (if (= c (- %n 1))
                  (vfpu-ieee fmul (vfpu-srcm cpu (vfc 0) vs %n c r)
                             (let* ((abs (ldb (byte 1 (+ 8 r)) tp))
                                    (v (if (= (ldb (byte 1 (+ 12 r)) tp) 1)
                                           (vfpu-pfx-const (+ tl (* 4 abs)))
                                           (if (= abs 1) (logand k #x7FFFFFFF) k))))
                               (if (= (ldb (byte 1 (+ 16 r)) tp) 1) (logxor v #x80000000) v)))
                  (vfpu-ieee fmul (vfpu-m vs %n r c) k))
              (vfc 2))))
;; VMMOV: the last column through the S prefix
(defvfpu vmmov (:p :t :q) (vd vs) "Matrix Move"
  (vfpu-mtx %n (r c) (if (= c (- %n 1)) (vfpu-srcm cpu (vfc 0) vs %n c r) (vfpu-m vs %n r c)) (vfc 2)))
;; VMIDT VMZERO VMONE: the last column's constants through the S prefix's abs and negations, the D
;; prefix as every matrix write takes it ([PSPAUTOTESTS] cpu/vfpu/prefix_consume: under D [0:1 x4]
;; they write their constants and eat the prefixes)
(defmacro vfpu-minit (n value)
  `(vfpu-mtx ,n (r c)
             (let ((v ,value))
               (if (= c (- ,n 1))
                   (let* ((sp (vfc 0)) (abs (ldb (byte 1 (+ 8 r)) sp))
                          (k (if (= v 0) (vfpu-pfx-const (* 4 abs)) (vfpu-pfx-const (+ 1 (* 4 abs))))))
                     (if (= (ldb (byte 1 (+ 16 r)) sp) 1) (logxor k #x80000000) k))
                   v))
             (vfc 2)))
(defvfpu vmidt (:p :t :q) (vd) "Matrix Identity" (vfpu-minit %n (if (= r c) #x3F800000 0)))
(defvfpu vmzero (:p :t :q) (vd) "Matrix Zero" (vfpu-minit %n 0))
(defvfpu vmone (:p :t :q) (vd) "Matrix One" (vfpu-minit %n #x3F800000))

;; VTFMn: lane i of vd (n lanes) the dot product of column i of the side-n matrix vs and the vector
;; vt; VHTFMn the same with vt one lane shorter and a one in its place (LANES of DEFINE-VFPU-TFM below
;; the side). The last lane's through the S
;; prefix on its column and the T prefix on vt, the lanes past vt the T prefix's constants (zero, or the
;; homogeneous one), the D prefix's lane 0 on the last lane [PPSSPP] Int_Vtfm
(defmacro define-vfpu-tfm (full side lanes)
  (let* ((homogeneous (< lanes side))
         (ds (loop for i below side collect (intern (format nil "D~D" i) :isa.mips)))
         (tadd (logior (loop for k from lanes below 4 sum (ash 1 (+ 12 k)))
                       (if homogeneous (ash 1 (* 2 (- side 1))) 0)))
         (tremove (loop for k from lanes below 4 sum (ash 3 (* 2 k)))))
    `(defmips ,full (:only :allegrex) (:asm ,(string-downcase (symbol-name full)) vd vs vt)
       (:doc ,(if homogeneous "Homogeneous Transform Vector by Matrix" "Transform Vector by Matrix"))
       (let (,@(loop for d in (butlast ds) for i from 0 collect
                     `(,d (vfpu-dot ,@(loop for k below 4 collect `(vfpu-m vs ,side ,k ,i))
                                    ,@(loop for k below 4 collect
                                            (cond ((< k lanes) `(vfr (vfpu-lane vt ,lanes ,k)))
                                                  ((and homogeneous (= k (- side 1))) #x3F800000)
                                                  (t 0))))))
             (,(car (last ds))
              (let ((tp (vfpu-rw (vfc 1) ,tremove ,tadd)))
                (vfpu-dot ,@(loop for k below 4 collect `(vfpu-srcm cpu (vfc 0) vs ,side ,(- side 1) ,k))
                          ,@(loop for k below 4 collect `(vfpu-src cpu tp vt ,lanes ,k))))))
         ,@(loop for d in (butlast ds) for i from 0 collect `(setf (vfr (vfpu-lane vd ,side ,i)) ,d))
         (vfpu-dst-last cpu vd ,side ,(car (last ds)))
         (vfpu-eat cpu)))))
(define-vfpu-tfm vtfm2.p 2 2)
(define-vfpu-tfm vtfm3.t 3 3)
(define-vfpu-tfm vtfm4.q 4 4)
(define-vfpu-tfm vhtfm2.p 2 1)
(define-vfpu-tfm vhtfm3.t 3 2)
(define-vfpu-tfm vhtfm4.q 4 3)
;; the encodings of VTFM2 VTFM3 VTFM4 at the other sizes (alxenc.lisp): a size of at least the side the
;; plain transform, a smaller one vt's first lanes, zeros, and the homogeneous one in the last
;; ([PSPAUTOTESTS] cpu/vfpu/undefined: VTFM4 at .p sums x, y and the column's last element)
(define-vfpu-tfm vtfm2.t 2 2)
(define-vfpu-tfm vtfm2.q 2 2)
(define-vfpu-tfm vtfm3.s 3 1)
(define-vfpu-tfm vtfm3.q 3 3)
(define-vfpu-tfm vtfm4.s 4 1)
(define-vfpu-tfm vtfm4.p 4 2)

;;; ---- the random generator (control registers 8 to 15) ----------------------------------

;; one step of the generator: five words kept across RCX0..7 (A and B and C and D their low and high
;; halves, E a nibble of each), A an LCG, B a xorshift, C and D a Pell-like sequence carrying into E;
;; the result A + B + D [PPSSPP] vrnd_generate ("matches the available test data"; how E is set is
;; PPSSPP's own guess there)
(defun vfpu-rnd (cpu)
  (declare (type mips cpu))
  (let* ((r (mips-vfc cpu))
         (a (logior (ldb (byte 16 0) (aref r 8)) (ash (ldb (byte 16 0) (aref r 12)) 16)))
         (b (logior (ldb (byte 16 0) (aref r 9)) (ash (ldb (byte 16 0) (aref r 13)) 16)))
         (c (logior (ldb (byte 16 0) (aref r 10)) (ash (ldb (byte 16 0) (aref r 14)) 16)))
         (d (logior (ldb (byte 16 0) (aref r 11)) (ash (ldb (byte 16 0) (aref r 15)) 16)))
         (e (logior (ldb (byte 4 16) (aref r 8)) (ash (ldb (byte 4 16) (aref r 9)) 4)
                    (ash (ldb (byte 4 16) (aref r 10)) 8) (ash (ldb (byte 4 16) (aref r 11)) 12)
                    (ash (ldb (byte 4 16) (aref r 12)) 16) (ash (ldb (byte 4 16) (aref r 13)) 20)
                    (ash (ldb (byte 4 16) (aref r 14)) 24) (ash (ldb (byte 4 16) (aref r 15)) 28))))
    (setq a (wrap 32 (+ (* 69069 a) 1)))
    (setq b (logxor b (wrap 32 (ash b 13))))
    (setq b (logxor b (ash b -17)))
    (setq b (logxor b (wrap 32 (ash b 5))))
    (let ((tt (wrap 32 (+ (* 2 d) c e))) (e2 (ash (+ c (ash d -1) e) -32)))
      (setq c d d tt e e2))
    (dotimes (i 4)
      (setf (aref r (+ 8 i)) (logior #x3F800000 (ash (ldb (byte 4 (* 4 i)) e) 16)
                                     (ldb (byte 16 0) (case i (0 a) (1 b) (2 c) (t d)))))
      (setf (aref r (+ 12 i)) (logior #x3F800000 (ash (ldb (byte 4 (+ 16 (* 4 i))) e) 16)
                                      (ldb (byte 16 16) (case i (0 a) (1 b) (2 c) (t d))))))
    (wrap 32 (+ a b d))))

;; VRNDS: the generator seeded from the single vs (through the S prefix): RCX i the seed's low (i < 4)
;; or high half with nibble i of the seed at bit 16 [PPSSPP] vrnd_init
(defmips vrnds.s (:only :allegrex) (:asm "vrnds.s" vs) (:doc "Vector Random Seed")
  (let ((seed (vfpu-src cpu (vfc 0) vs 1 0)))
    (dotimes (i 8)
      (setf (vfc (+ 8 i)) (logior #x3F800000 (ldb (byte 16 (* 16 (floor i 4))) seed)
                                  (ash (ldb (byte 4 (* 4 i)) seed) 16))))
    (vfpu-eat cpu)))
;; VRNDI VRNDF1 VRNDF2: a value per lane from the last lane to the first: the word, a single in [1, 2),
;; one in [2, 4); the D prefix's lane 0 acts on the last lane alone [PPSSPP] Int_VrndX
(defmacro vfpu-rndx (n top)
  (let ((vars (loop for k below n collect (gensym "R"))))
    `(let* (,@(loop for v in (reverse vars)
                    collect `(,v ,(if top `(logior ,top (logand (vfpu-rnd cpu) #x7FFFFF)) '(vfpu-rnd cpu)))))
       ,@(loop for v in (butlast vars) for k from 0 collect `(setf (vfr (vfpu-lane vd ,n ,k)) ,v))
       (vfpu-dst-last cpu vd ,n ,(car (last vars)))
       (vfpu-eat cpu))))
(defvfpu vrndi (:s :p :t :q) (vd) "Vector Random Integer" (vfpu-rndx %n nil))
(defvfpu vrndf1 (:s :p :t :q) (vd) "Vector Random Float in [1, 2)" (vfpu-rndx %n #x3F800000))
(defvfpu vrndf2 (:s :p :t :q) (vd) "Vector Random Float in [2, 4)" (vfpu-rndx %n #x40000000))

;;; ---- half floats and packed integers ---------------------------------------------------

;; a single as a half: the significand truncated, below 2^-14 a zero, from 65536 an infinity, an infinity
;; or NaN keeping its low ten significand bits [PPSSPP] vfpu_f2h (cpu/vfpu/specials)
(defun vfpu-f2h (f)
  (declare (type (unsigned-byte 32) f))
  (let ((s (ash (ldb (byte 1 31) f) 15)) (e (ldb (byte 8 23) f)) (m (ldb (byte 23 0) f)))
    (cond ((= e 255) (logior s #x7C00 (ldb (byte 10 0) m)))
          ((< e 113) s)
          ((>= e 143) (logior s #x7C00))
          (t (logior s (ash (- e 112) 10) (ash m -13))))))
;; lane I of vs through the S prefix as four lanes, a swizzle past the vector a plain zero
(defmacro vfpu-src4 (n i) `(if (vfpu-past (vfc 0) ,n ,i) 0 (vfpu-src cpu (vfc 0) vs ,n ,i)))
;; (vfpu-out M (V...)): write the M-lane result V... to vd through the D prefix
(defmacro vfpu-out (m &rest vals)
  (let ((vars (loop for v in vals collect (gensym "O"))))
    `(let (,@(loop for v in vars for x in vals collect `(,v ,x)))
       ,@(loop for v in vars for k from 0 collect `(vfpu-dst cpu vd ,m ,k ,v))
       (vfpu-eat cpu))))
;; VF2H: pairs of lanes packed as halves, the low half the first (.s and .p a single, .t and .q a pair);
;; VH2F: the halves of the first word (.s) or two words (the other sizes) as singles [PPSSPP] Int_Vf2h,
;; Int_Vh2f
(defmacro vfpu-pack2 (n a b) `(logior (vfpu-f2h (vfpu-src4 ,n ,a)) (ash (vfpu-f2h (vfpu-src4 ,n ,b)) 16)))
(defvfpu vf2h (:s :p) (vd vs) "Vector Float to Half" (vfpu-out 1 (vfpu-pack2 %n 0 1)))
(defvfpu vf2h (:t :q) (vd vs) "Vector Float to Half" (vfpu-out 2 (vfpu-pack2 %n 0 1) (vfpu-pack2 %n 2 3)))
(defvfpu vh2f (:s) (vd vs) "Vector Half to Float"
  (let ((w (vfpu-src cpu (vfc 0) vs 1 0)))
    (vfpu-out 2 (vfpu-h2f (ldb (byte 16 0) w)) (vfpu-h2f (ldb (byte 16 16) w)))))
(defvfpu vh2f (:p :t :q) (vd vs) "Vector Half to Float"
  (let ((w0 (vfpu-src cpu (vfc 0) vs %n 0)) (w1 (vfpu-src cpu (vfc 0) vs %n 1)))
    (vfpu-out 4 (vfpu-h2f (ldb (byte 16 0) w0)) (vfpu-h2f (ldb (byte 16 16) w0))
              (vfpu-h2f (ldb (byte 16 0) w1)) (vfpu-h2f (ldb (byte 16 16) w1)))))
;; VUC2I: the four unsigned bytes of the first lane as words, each byte repeated and halved (FFh ->
;; 7FFFFFFFh); VC2I: the four signed bytes as the words' top bytes; VUS2I and VS2I: the halves of one
;; lane (.s) or two (the others) as words, unsigned shifted to bit 15, signed to bit 16 [PPSSPP] Int_Vx2i.
;; VUC2I's and VC2I's encodings with the size bits of .q do the same ([PSPAUTOTESTS] cpu/vfpu/convert)
(defmacro vfpu-ucb (w k) `(ash (* (ldb (byte 8 (* 8 ,k)) ,w) #x01010101) -1))
;; binutils' name for VUC2I is vuc2ifs
(defvfpu vuc2ifs (:s :q) (vd vs) "Vector Unsigned Char to Integer"
  (let ((w (vfpu-src cpu (vfc 0) vs 1 0)))
    (vfpu-out 4 (vfpu-ucb w 0) (vfpu-ucb w 1) (vfpu-ucb w 2) (vfpu-ucb w 3))))
(defvfpu vc2i (:s :q) (vd vs) "Vector Char to Integer"
  (let ((w (vfpu-src cpu (vfc 0) vs 1 0)))
    (vfpu-out 4 (ash (ldb (byte 8 0) w) 24) (ash (ldb (byte 8 8) w) 24) (ash (ldb (byte 8 16) w) 24)
              (logand w #xFF000000))))
(defvfpu vus2i (:s) (vd vs) "Vector Unsigned Short to Integer"
  (let ((w (vfpu-src cpu (vfc 0) vs 1 0)))
    (vfpu-out 2 (ash (ldb (byte 16 0) w) 15) (ash (ldb (byte 16 16) w) 15))))
(defvfpu vus2i (:p :t :q) (vd vs) "Vector Unsigned Short to Integer"
  (let ((w0 (vfpu-src cpu (vfc 0) vs %n 0)) (w1 (vfpu-src cpu (vfc 0) vs %n 1)))
    (vfpu-out 4 (ash (ldb (byte 16 0) w0) 15) (ash (ldb (byte 16 16) w0) 15)
              (ash (ldb (byte 16 0) w1) 15) (ash (ldb (byte 16 16) w1) 15))))
(defvfpu vs2i (:s) (vd vs) "Vector Short to Integer"
  (let ((w (vfpu-src cpu (vfc 0) vs 1 0)))
    (vfpu-out 2 (ash (ldb (byte 16 0) w) 16) (logand w #xFFFF0000))))
(defvfpu vs2i (:p :t :q) (vd vs) "Vector Short to Integer"
  (let ((w0 (vfpu-src cpu (vfc 0) vs %n 0)) (w1 (vfpu-src cpu (vfc 0) vs %n 1)))
    (vfpu-out 4 (ash (ldb (byte 16 0) w0) 16) (logand w0 #xFFFF0000)
              (ash (ldb (byte 16 0) w1) 16) (logand w1 #xFFFF0000))))
;; VI2UC: four lanes' bits 30..23 (a negative word 0) packed as bytes; VI2C: their top bytes; VI2US and
;; VI2S: pairs of lanes' bits 30..15 (negative 0) or top halves packed as halves (.p a single, .t and .q a
;; pair); the lanes through the S prefix as four [PPSSPP] Int_Vi2x
(defmacro vfpu-pos (x) `(let ((v ,x)) (if (logbitp 31 v) 0 v)))
(defmacro vfpu-uc (i) `(ash (ldb (byte 8 23) (vfpu-pos (vfpu-src4 4 ,i))) ,(* 8 i)))
(defmacro vfpu-c (i) `(ash (ldb (byte 8 24) (vfpu-src4 4 ,i)) ,(* 8 i)))
(defvfpu vi2uc (:q) (vd vs) "Vector Integer to Unsigned Char"
  (vfpu-out 1 (logior (vfpu-uc 0) (vfpu-uc 1) (vfpu-uc 2) (vfpu-uc 3))))
(defvfpu vi2c (:q) (vd vs) "Vector Integer to Char"
  (vfpu-out 1 (logior (vfpu-c 0) (vfpu-c 1) (vfpu-c 2) (vfpu-c 3))))
(defmacro vfpu-i2us (n a b) `(logior (ldb (byte 16 15) (vfpu-pos (vfpu-src4 ,n ,a))) (ash (ldb (byte 16 15) (vfpu-pos (vfpu-src4 ,n ,b))) 16)))
(defmacro vfpu-i2s (n a b) `(logior (ldb (byte 16 16) (vfpu-src4 ,n ,a)) (ash (ldb (byte 16 16) (vfpu-src4 ,n ,b)) 16)))
(defvfpu vi2us (:p) (vd vs) "Vector Integer to Unsigned Short" (vfpu-out 1 (vfpu-i2us %n 0 1)))
(defvfpu vi2us (:t :q) (vd vs) "Vector Integer to Unsigned Short" (vfpu-out 2 (vfpu-i2us %n 0 1) (vfpu-i2us %n 2 3)))
(defvfpu vi2s (:p) (vd vs) "Vector Integer to Short" (vfpu-out 1 (vfpu-i2s %n 0 1)))
(defvfpu vi2s (:t :q) (vd vs) "Vector Integer to Short" (vfpu-out 2 (vfpu-i2s %n 0 1) (vfpu-i2s %n 2 3)))
;; VT4444 VT5551 VT5650: four ABGR8888 lanes as 16-bit colours, two to a word, low first [PPSSPP]
;; Int_ColorConv; a swizzle past the vector is a zero here *(the console reuses a previous colour,
;; PPSSPP notes, unmeasured)*
(defmacro vfpu-col (kind w)
  `(let ((c ,w))
     ,(ecase kind
        (:4444 '(logior (ash (ldb (byte 4 28) c) 12) (ash (ldb (byte 4 20) c) 8) (ash (ldb (byte 4 12) c) 4) (ldb (byte 4 4) c)))
        (:5551 '(logior (ash (ldb (byte 1 31) c) 15) (ash (ldb (byte 5 19) c) 10) (ash (ldb (byte 5 11) c) 5) (ldb (byte 5 3) c)))
        (:5650 '(logior (ash (ldb (byte 5 19) c) 11) (ash (ldb (byte 6 10) c) 5) (ldb (byte 5 3) c))))))
(defmacro vfpu-colq (kind)
  `(vfpu-out 2 (logior (vfpu-col ,kind (vfpu-src4 4 0)) (ash (vfpu-col ,kind (vfpu-src4 4 1)) 16))
             (logior (vfpu-col ,kind (vfpu-src4 4 2)) (ash (vfpu-col ,kind (vfpu-src4 4 3)) 16))))
(defvfpu vt4444 (:q) (vd vs) "Vector Convert to 4444" (vfpu-colq :4444))
(defvfpu vt5551 (:q) (vd vs) "Vector Convert to 5551" (vfpu-colq :5551))
(defvfpu vt5650 (:q) (vd vs) "Vector Convert to 5650" (vfpu-colq :5650))

;;; ---- the instructions that rewrite their prefixes ([PPSSPP] VFPURewritePrefix: some fields of the
;;; S or T prefix forced, the others kept; both operands then read vs, or vs and vt) -------------

;; a swizzle field of lanes A B C D, and the negations of lanes A B C D
(defun vfpu-swz (a b c d) (logior a (ash b 2) (ash c 4) (ash d 6)))
(defun vfpu-neg (a b c d) (ash (logior a (ash b 1) (ash c 2) (ash d 3)) 16))

;; VOCP: 1 - x (the S prefix's negations forced, T the constant one, its abs giving 1/3) [PPSSPP]
;; Int_Vocp, a sum: a NaN 7F800001h (header)
(defvfpu vocp (:s :p :t :q) (vd vs) "Vector One's Complement"
  (let ((sp (logior (vfc 0) #xF0000)) (tp (vfpu-rw (vfc 1) #xFF #xF055)))
    (vfpu-lanes %n (i) (if (vfpu-past (vfc 0) %n i)
                           0
                           (vfpu-ieee fadd (vfpu-src cpu tp vs %n i) (vfpu-src cpu sp vs %n i))))))
;; VSOCP: each lane x as the pair 1 - x, x, saturated to [0, 1] (twice the lanes: .s a pair, .p a quad);
;; the D prefix's mask only [PPSSPP] Int_Vsocp
(defmacro vfpu-socp (n m)
  `(let ((sp (vfpu-rw (vfc 0) #xF00FF (logior (vfpu-swz 0 0 1 1) (vfpu-neg 1 0 1 0))))
         (tp (vfpu-rw (vfc 1) #xFF (logior #xF000 (vfpu-swz 1 0 1 0)))))
     (setf (vfc 2) (logand (vfc 2) #xF00))
     (vfpu-out ,m ,@(loop for i below m collect
                          `(vfpu-sat 1 0 (vfpu-ieee fadd (vfpu-src cpu tp vs ,n ,i) (vfpu-src cpu sp vs ,n ,i)))))))
(defvfpu vsocp (:s) (vd vs) "Vector Saturated One's Complement Pair" (vfpu-socp 1 2))
(defvfpu vsocp (:p) (vd vs) "Vector Saturated One's Complement Pair" (vfpu-socp 2 4))
;; VBFY1 (x+y, x-y, z+w, z-w) and VBFY2 (x+z, y+w, x-z, y-w): S's negations and T's swizzle forced
;; [PPSSPP] Int_Vbfy
(defmacro vfpu-bfy (n neg swz)
  `(let ((sp (logior (vfc 0) ,neg)) (tp (vfpu-rw (vfc 1) #xFF ,swz)))
     (vfpu-lanes ,n (i) (vfpu-ieee fadd (vfpu-src cpu sp vs ,n i) (vfpu-src cpu tp vs ,n i)))))
(defvfpu vbfy1 (:p :q) (vd vs) "Vector Butterfly 1" (vfpu-bfy %n #xA0000 #xB1))
(defvfpu vbfy2 (:q) (vd vs) "Vector Butterfly 2" (vfpu-bfy %n #xC0000 #x4E))
;; VSRT1..4: a step of a sort, lanes against T's forced swizzle (yxwz or wzyx) of vs, VMIN/VMAX's order
;; and ties [PPSSPP] Int_Vsrt1..4
(defmacro vfpu-mn (a b) `(let ((x ,a) (y ,b)) (if (< (vfpu-key x) (vfpu-key y)) x y)))
(defmacro vfpu-mx (a b) `(let ((x ,a) (y ,b)) (if (> (vfpu-key x) (vfpu-key y)) x y)))
(defmacro vfpu-srt (swz ops)
  `(let ((sp (vfc 0)) (tp (vfpu-rw (vfc 1) #xFF ,swz)))
     (vfpu-out 4 ,@(loop for op in ops for i from 0
                         collect (if (eq op :min)
                                     `(vfpu-mn (vfpu-src cpu tp vs 4 ,i) (vfpu-src cpu sp vs 4 ,i))
                                     `(vfpu-mx (vfpu-src cpu sp vs 4 ,i) (vfpu-src cpu tp vs 4 ,i)))))))
(defvfpu vsrt1 (:q) (vd vs) "Vector Sort 1" (vfpu-srt #xB1 (:min :max :min :max)))
(defvfpu vsrt2 (:q) (vd vs) "Vector Sort 2" (vfpu-srt #x1B (:min :min :max :max)))
(defvfpu vsrt3 (:q) (vd vs) "Vector Sort 3" (vfpu-srt #xB1 (:max :min :max :min)))
(defvfpu vsrt4 (:q) (vd vs) "Vector Sort 4" (vfpu-srt #x1B (:max :max :min :min)))
;; VCRS.T: (y1 z2, z1 x2, x1 y2), half a cross product, the swizzles forced [PPSSPP] Int_Vcrs
(defvfpu vcrs (:t) (vd vs vt) "Vector Cross Product, half"
  (let ((sp (vfpu-rw (vfc 0) #x3F 9)) (tp (vfpu-rw (vfc 1) #x3F #x12)))
    (vfpu-lanes 3 (i) (vfpu-ieee fmul (vfpu-src cpu sp vs 3 i) (vfpu-src cpu tp vt 3 i)))))
;; VDET: VDOT's sum of vs, lane 1 negated, and vt, lanes 0 and 1 swapped: x1 y2 - y1 x2 at .p [PPSSPP]
;; Int_Vdet, and at the other sizes the same sum with the lanes past y (z1 z2, w1 w2) added and the
;; swapped lane past .s a zero, so .s gives 0 ([PSPAUTOTESTS] cpu/vfpu/undefined)
(defvfpu vdet (:s :p :t :q) (vd vs vt) "Vector Determinant"
  (let ((sp (vfc 0)) (tp (vfpu-rw (vfc 1) #x0F 1)))
    (vfpu-single-out (vfpu-pdot %n sp tp (1)))))
;; VFAD: the sum of the lanes (a dot product with ones); VAVG: their mean (with 1/2, 1/3, 1/4) [PPSSPP]
;; Int_Vfad, Int_Vavg
(defmacro vfpu-sum (n tp)
  `(let ((sp (vfc 0)) (tp ,tp))
     (vfpu-single-out (vfpu-dot (vfpu-src cpu sp vs ,n 0) (vfpu-src cpu sp vs ,n 1)
                                (vfpu-src cpu sp vs ,n 2) (vfpu-src cpu sp vs ,n 3)
                                (vfpu-src cpu tp vs 4 0) (vfpu-src cpu tp vs 4 1)
                                (vfpu-src cpu tp vs 4 2) (vfpu-src cpu tp vs 4 3)))))
(defvfpu vfad (:p :t :q) (vd vs) "Vector Funnel Add" (vfpu-sum %n (vfpu-rw (vfc 1) #xFF #xF055)))
(defvfpu vavg (:p :t :q) (vd vs) "Vector Average"
  (vfpu-sum %n (vfpu-rw (vfc 1) #xFFF (case %n (2 #xF0FF) (3 #xFF55) (t #xFFAA)))))

;; VCRSP.T (the cross product) and VQMUL.Q (the quaternion product): VDOT's sums of vs and vt's lanes
;; rearranged, the prefixes on the last lane's alone (T's swizzle and negations forced), the D prefix's
;; lane 0 on the last lane [PPSSPP] Int_CrossQuat (cpu/vfpu/nan_gen)
(defmacro vfpu-raw (reg n k) (if (< k n) `(vfr (vfpu-lane ,reg ,n ,k)) 0))
(defmacro vfpu-rneg (x) `(logxor ,x #x80000000))
(defmacro vfpu-sdot (n a b c d)
  `(vfpu-dot (vfpu-raw vs ,n 0) (vfpu-raw vs ,n 1) (vfpu-raw vs ,n 2) (vfpu-raw vs ,n 3) ,a ,b ,c ,d))
;; the last lane: VDOT's sum of vs and vt (N-lane vectors) through the prefixes, T's swizzle and
;; negations TADD
(defmacro vfpu-plast (n tadd)
  `(let ((sp (vfc 0)) (tp (vfpu-rw (vfc 1) #xF00FF ,tadd)))
     (vfpu-pdot ,n sp tp)))
;; VCRSP's encoding at .s and .p writes zeros ([PSPAUTOTESTS] cpu/vfpu/undefined, overlap_vcrsp)
(defvfpu vcrsp (:s :p) (vd vs vt) "(no instruction: VCRSP's encoding at .s and .p, zeros)"
  (vfpu-lanes %n (i) 0))
;; VCRSP.T computes z, y, then x, each written before the next reads the registers: a destination
;; that overlaps a source feeds the later lanes ([PSPAUTOTESTS] cpu/vfpu/overlap_vcrsp). x and y are
;; the sums of their two products alone, z VDOT's of the lanes its prefixes leave (VFPU-PDOT): an
;; infinity in a lane none of its products takes gives no NaN (cpu/vfpu/vector)
(defvfpu vcrsp (:t) (vd vs vt) "Vector Cross Product"
  (vfpu-dst-last cpu vd 3 (vfpu-plast 3 #x200B1))
  (setf (vfr (vfpu-lane vd 3 1)) (vfpu-dot (vfpu-raw vs 3 2) (vfpu-raw vs 3 0) 0 0
                                           (vfpu-raw vt 3 0) (vfpu-rneg (vfpu-raw vt 3 2)) 0 0))
  (setf (vfr (vfpu-lane vd 3 0)) (vfpu-dot (vfpu-raw vs 3 1) (vfpu-raw vs 3 2) 0 0
                                           (vfpu-raw vt 3 2) (vfpu-rneg (vfpu-raw vt 3 1)) 0 0))
  (vfpu-eat cpu))
(defvfpu vqmul (:q) (vd vs vt) "Vector Quaternion Multiply"
  (let ((d0 (vfpu-sdot 4 (vfpu-raw vt 4 3) (vfpu-raw vt 4 2) (vfpu-rneg (vfpu-raw vt 4 1)) (vfpu-raw vt 4 0)))
        (d1 (vfpu-sdot 4 (vfpu-rneg (vfpu-raw vt 4 2)) (vfpu-raw vt 4 3) (vfpu-raw vt 4 0) (vfpu-raw vt 4 1)))
        (d2 (vfpu-sdot 4 (vfpu-raw vt 4 1) (vfpu-rneg (vfpu-raw vt 4 0)) (vfpu-raw vt 4 3) (vfpu-raw vt 4 2)))
        (d3 (vfpu-plast 4 #x700E4)))
    (setf (vfr (vfpu-lane vd 4 0)) d0 (vfr (vfpu-lane vd 4 1)) d1 (vfr (vfpu-lane vd 4 2)) d2)
    (vfpu-dst-last cpu vd 4 d3)
    (vfpu-eat cpu)))

;;; ---- the functions ----------------------------------------------------------------------
;;; One quadratic interpolator ([PPSSPP] MIPSVFPUUtils.cpp's description, its coefficients fitted to
;;; fp64's hardware-derived tables, PPSSPP issue 16946; gen/vfputab.lisp): a 23-bit index's top 7 bits
;;; pick one of 128 segments (c0, m, n, e); its low 16 bits x2 enter the linear term whole, m x2 / 2^17
;;; floored; the squared term sees the distance t of x2's top 10 bits from the segment's middle, t^2
;;; rounded up to a multiple of 256, n t^2 / 2^17 floored on its own. The sum is a significand in ulps
;;; of 2^(e - 150), truncated to 22 bits as every VFPU result is.

;; c0 m n e of segment K of table TAB
(defmacro vfpu-seg (tab k i) `(aref ,tab (+ (* 4 ,k) ,i)))
(defun vfpu-square (x2)
  (declare (type (unsigned-byte 16) x2))
  (let ((tt (abs (- (ash x2 -6) 512)))) (ash (+ (* tt tt) 255) -8)))
;; the untruncated value of segment K at X2
(defun vfpu-interp (tab k x2)
  (declare (type (simple-array (signed-byte 32) (512)) tab) (type (unsigned-byte 8) k) (type (unsigned-byte 16) x2))
  (+ (vfpu-seg tab k 0) (ash (* (vfpu-seg tab k 1) x2) -17) (ash (* (vfpu-seg tab k 2) (vfpu-square x2)) -9)))
;; the bits of the result of table TAB at the 23-bit INDEX: its segment's binade, the sum, 22 bits; then
;; BIAS added to the exponent field (the reciprocal's and the square roots' exponent arithmetic)
(defun vfpu-interp-bits (tab index bias)
  (declare (type (simple-array (signed-byte 32) (512)) tab) (type (unsigned-byte 32) index) (type (signed-byte 64) bias))
  (let ((k (ldb (byte 7 16) index)))
    (logand (wrap 32 (+ (ash (- (vfpu-seg tab k 3) 1) 23) bias (vfpu-interp tab k (ldb (byte 16 0) index)))) #xFFFFFFFC)))
;; V / 2^FRAC as a single (V fits 24 bits once normalized), negative when NEG (a zero too)
(defun vfpu-fixed-bits (v frac neg)
  (declare (type (unsigned-byte 64) v) (type (unsigned-byte 8) frac))
  (let ((s (if neg #x80000000 0)))
    (if (= v 0)
        s
        (let* ((top (- (integer-length v) 1))
               (m (if (<= top 23) (ash v (- 23 top)) (ash v (- 23 top)))))
          (+ s (ash (+ (- top frac) 127) 23) (logand m #x7FFFFF))))))

;; 1/x: normal x with a normal result through the table, the exponent negated; else a zero or
;; denormal gives an infinity, a NaN 7F800001h, the rest a zero, each with x's sign [PPSSPP] vfpu_rcp
(defun vfpu-rcp (x)
  (declare (type (unsigned-byte 32) x))
  (if (<= (wrap 32 (- (wrap 32 (ash x 1)) #x01000000)) #xFC000000)
      (vfpu-interp-bits *vfpu-rcp-seg* x (- (ash 127 23) (logand x #xFF800000)))
      (let ((a (logand x #x7FFFFFFF)))
        (logxor (logand x #x80000000) (cond ((< a #x800000) #x7F800000) ((> a #x7F800000) #x7F800001) (t 0))))))
;; the square roots: a positive normal x halved into (x + 2^23) / 2's index, the result's exponent
;; that half's (sqrt) or its negation (rsqrt); sqrt of a zero or denormal +0, of a negative or NaN
;; 7F800001h, of +inf +inf; rsqrt of a zero or denormal an infinity of its sign, of a negative
;; FF800001h, of a NaN 7F800001h, of +inf 0 [PPSSPP] vfpu_sqrt, vfpu_rsqrt
(defun vfpu-sqrt (x)
  (declare (type (unsigned-byte 32) x))
  (if (< (wrap 32 (- x #x800000)) #x7F000000)
      (let ((w (ash (+ x #x800000) -1)))
        (vfpu-interp-bits *vfpu-sqrt-seg* w (- (logand w #x7F800000) (ash 64 23))))
      (cond ((< (logand x #x7FFFFFFF) #x800000) 0) ((= x #x7F800000) #x7F800000) (t #x7F800001))))
(defun vfpu-rsqrt (x)
  (declare (type (unsigned-byte 32) x))
  (if (< (wrap 32 (- x #x800000)) #x7F000000)
      (let ((w (ash (+ x #x800000) -1)))
        (vfpu-interp-bits *vfpu-rsqrt-seg* w (- (ash 64 23) (logand w #x7F800000))))
      (cond ((< (logand x #x7FFFFFFF) #x800000) (logior (logand x #x80000000) #x7F800000))
            ((logbitp 31 x) #xFF800001) ((> x #x7F800000) #x7F800001) (t 0))))

;; the sine of a quarter-wave angle in [0, 2^23] (0 to pi/2), fixed point with 28 fraction bits: the
;; table indexed from the quarter's top, each segment's result truncated to 4 of its ulps
(defun vfpu-sin-fixed (arg)
  (declare (type (unsigned-byte 32) arg))
  (cond ((= arg 0) 0)
        ((= arg #x800000) #x10000000)
        (t (let* ((y (- #x800000 arg)) (k (ldb (byte 7 16) y)) (e (vfpu-seg *vfpu-sin-seg* k 3))
                  (v (logand (vfpu-interp *vfpu-sin-seg* k (ldb (byte 16 0) y)) #xFFFFFFFC)))
             (if (>= e 122) (ash v (- e 122)) (ash v (- e 122)))))))
;; an angle in quarter turns (the VFPU's unit) to a half turn in 2^-23 quarter turns, and whether the
;; half turn is odd; an infinity or NaN gives -1 (with the large exponents' quirks PPSSPP measured)
(defun vfpu-sin-reduce (x)
  (declare (type (unsigned-byte 32) x))
  (let ((e (ldb (byte 8 23) x)) (m (logior (ldb (byte 23 0) x) #x800000)))
    (if (= e 255)
        -1
        (let ((s (cond ((< e 127) (if (< e (- 127 23)) 0 (ash m (- e 127))))
                       ((> e 127) (if (or (and (>= (- e 127) 25) (< (- e 127) 32)) (= (logand e #x9F) #x9F))
                                      0
                                      (wrap 32 (ash m (logand (- e 127) 31)))))
                       (t m))))
          (ldb (byte 25 0) s)))))
(defun vfpu-sin (x)
  (declare (type (unsigned-byte 32) x))
  (let ((r (vfpu-sin-reduce x)))
    (if (< r 0)
        (logxor (logand x #x80000000) #x7F800001)
        (let* ((a (ldb (byte 24 0) r)) (odd (ldb (byte 1 24) r)) (a2 (if (> a #x800000) (- #x1000000 a) a)))
          (vfpu-fixed-bits (vfpu-sin-fixed a2) 28 (/= (ldb (byte 1 31) x) odd))))))
(defun vfpu-cos (x)
  (declare (type (unsigned-byte 32) x))
  (let ((r (vfpu-sin-reduce x)))
    (if (< r 0)
        #x7F800001
        (let* ((a (ldb (byte 24 0) r)) (neg (= (ldb (byte 1 24) r) 1)))
          (when (>= a #x800000) (setq a (- #x1000000 a) neg (not neg)))
          (vfpu-fixed-bits (vfpu-sin-fixed (- #x800000 a)) 28 neg)))))

;; asin x times 2/pi: |x| above 1 a NaN of x's sign; else |x| in 23-bit fixed point (below 2^-23 a
;; zero), its table value with 30 fraction bits (the first segment linear, to 2 ulps) [PPSSPP] vfpu_asin
(defun vfpu-asin (x)
  (declare (type (unsigned-byte 32) x))
  (let ((s (logand x #x80000000)) (a (logand x #x7FFFFFFF)))
    (if (> a #x3F800000)
        (logxor #x7F800001 s)
        (let* ((e (ash a -23)) (m (logior (ldb (byte 23 0) a) #x800000))
               (fx (if (< e 104) 0 (ash m (- e 127))))
               (v (cond ((= fx 0) 0)
                        ((= fx #x800000) (ash 1 30))
                        (t (let* ((k (ldb (byte 7 16) fx)) (se (vfpu-seg *vfpu-asin-seg* k 3))
                                  (w (logand (vfpu-interp *vfpu-asin-seg* k (ldb (byte 16 0) fx))
                                             (if (= k 0) #xFFFFFFFE #xFFFFFFFC))))
                             (ash w (- se 120)))))))
          (vfpu-fixed-bits v 30 (/= s 0))))))

;; 2^x: a zero or denormal 1, a NaN 7F800001h, -126 and below +0, 128 and above +inf; else x * 2^23
;; truncated toward zero (one less when negative), its integer part the exponent and its fraction the
;; table's index [PPSSPP] vfpu_exp2 (rexp2: of -x)
(defun vfpu-exp2 (x)
  (declare (type (unsigned-byte 32) x))
  (let ((a (logand x #x7FFFFFFF)) (neg (logbitp 31 x)))
    (cond ((<= a #x7FFFFF) #x3F800000)
          ((> a #x7F800000) #x7F800001)
          ((and neg (>= a #x42FC0000)) 0)
          ((and (not neg) (>= a #x43000000)) #x7F800000)
          (t (let* ((e (ash a -23)) (m (logior (ldb (byte 23 0) a) #x800000))
                    (fx (cond ((>= e 127) (ash m (- e 127))) ((< e 104) 0) (t (ash m (- e 127)))))
                    (f (wrap 32 (if neg (- -1 fx) fx)))
                    (frac (ldb (byte 23 0) f)))
               (wrap 32 (+ #x3F800000 (logand f #xFF800000)
                           (if (= frac 0) 0 (- (vfpu-interp-bits *vfpu-exp2-seg* frac 0) #x3F800000)))))))))

;; log2 x: a zero or denormal -inf, a negative 7F800001h, a NaN 7F800001h, +inf +inf; else the exponent
;; plus the table's log2 of the significand, truncated toward zero to 22 significant bits, the
;; coefficients' low bits dropped where the step is coarser [PPSSPP] vfpu_log2
(defun vfpu-log2 (x)
  (declare (type (unsigned-byte 32) x))
  (cond ((<= (logand x #x7FFFFFFF) #x7FFFFF) #xFF800000)
        ((logbitp 31 x) #x7F800001)
        ((= (ash x -23) 255) (+ #x7F800000 (if (/= (ldb (byte 23 0) x) 0) 1 0)))
        (t (let* ((ex (- (ash x -23) 127)) (index (ldb (byte 23 0) x))
                  (d (cond ((< ex 0) 7) ((< ex 2) 0) (t (- (integer-length ex) 1))))
                  (p (ash 1 d)) (step (ash (ash 4 d) 17))
                  (k (ldb (byte 7 16) index)) (x2 (ldb (byte 16 0) index))
                  (sn (vfpu-seg *vfpu-log2-seg* k 2))
                  (n (if (< sn 0) (- (logand (- sn) (lognot (- p 1)))) (logand sn (lognot (- p 1)))))
                  (c0 (logand (+ (vfpu-seg *vfpu-log2-seg* k 0) (* 2 (- sn n))) (lognot (- p 1))))
                  (sq (logand (ash (* n (vfpu-square x2)) -9) (lognot (- p 1))))
                  (m (logand (vfpu-seg *vfpu-log2-seg* k 1) (lognot (- (ash 4 d) 1))))
                  (y (+ (ash (+ c0 sq) 17) (* m x2)))
                  (frac (if (>= ex 0) (logand y (lognot (- step 1))) (- (logand (- y) (lognot (- step 1))))))
                  (sum (+ (ash ex 41) frac)))
             (vfpu-fixed-bits (abs sum) 41 (< ex 0))))))

;; VRCP VRSQ VSIN VCOS VEXP2 VLOG2 VSQRT VASIN, and VNRCP VNSIN (negated: the S prefix's lane-0
;; negation not applied to the last lane) and VREXP2 (2^-x, the same): the "last lane" prefixes
;; [PPSSPP] Int_VV2Op
(defmacro vfpu-fn (n fn &optional negated)
  `(vfpu-last ,n (x) ,(if negated `(logxor (,fn x) #x80000000) `(,fn x))))
(defmacro vfpu-fn-nopfxneg (n form)
  `(let ((saved (vfc 0)))
     (setf (vfc 0) (logand saved #xFFFEFFFF))
     ,form))
(defvfpu vrcp (:s :p :t :q) (vd vs) "Vector Reciprocal" (vfpu-fn %n vfpu-rcp))
(defvfpu vrsq (:s :p :t :q) (vd vs) "Vector Reciprocal Square Root" (vfpu-fn %n vfpu-rsqrt))
(defvfpu vsin (:s :p :t :q) (vd vs) "Vector Sine, in quarter turns" (vfpu-fn %n vfpu-sin))
(defvfpu vcos (:s :p :t :q) (vd vs) "Vector Cosine, in quarter turns" (vfpu-fn %n vfpu-cos))
(defvfpu vexp2 (:s :p :t :q) (vd vs) "Vector Exponent Base 2" (vfpu-fn %n vfpu-exp2))
(defvfpu vlog2 (:s :p :t :q) (vd vs) "Vector Logarithm Base 2" (vfpu-fn %n vfpu-log2))
(defvfpu vsqrt (:s :p :t :q) (vd vs) "Vector Square Root" (vfpu-fn %n vfpu-sqrt))
(defvfpu vasin (:s :p :t :q) (vd vs) "Vector Arc Sine, in quarter turns" (vfpu-fn %n vfpu-asin))
(defvfpu vnrcp (:s :p :t :q) (vd vs) "Vector Negative Reciprocal"
  (vfpu-fn-nopfxneg %n (vfpu-fn %n vfpu-rcp t)))
(defvfpu vnsin (:s :p :t :q) (vd vs) "Vector Negative Sine"
  (vfpu-fn-nopfxneg %n (vfpu-fn %n vfpu-sin t)))
(defmacro vfpu-rexp2 (x) `(vfpu-exp2 (logxor ,x #x80000000)))
(defvfpu vrexp2 (:s :p :t :q) (vd vs) "Vector Reciprocal Exponent Base 2"
  (vfpu-fn-nopfxneg %n (vfpu-fn %n vfpu-rexp2)))

;; VROT: a row of a rotation matrix from the angle vs (quarter turns): lane vrot[3:2] its sine (negated
;; with vrot[4]; every lane when it is also the cosine's), lane vrot[1:0] its cosine, the others zero.
;; An S prefix acts on the sine alone (its lane-0 negation left out, a swizzle past x giving a zero); the
;; D prefix acts on every lane but the cosine's. When vd and vs share a matrix and a lane of vd is vs,
;; the cosine is that lane's value's [PPSSPP] Int_Vrot
(defmacro vfpu-pick (i d0 d1 d2 d3) `(case ,i (0 ,d0) (1 ,d1) (2 ,d2) (t ,d3)))
(defvfpu vrot (:p :t :q) (vd vs vrot) "Vector Rotation Matrix Row"
  (let* ((x (vfr vs)) (sp (vfc 0)) (sl (ldb (byte 2 2) vrot)) (cl (ldb (byte 2 0) vrot))
         (sine (if (= sp #xE4)
                   (if (logbitp 4 vrot) (logxor (vfpu-sin x) #x80000000) (vfpu-sin x))
                   (if (vfpu-past1 sp)
                       0
                       (let ((v (vfpu-sin (vfpu-src1 (logand sp #xFFFEFFFF) x))))
                         (if (logbitp 4 vrot) (logxor v #x80000000) v)))))
         (d0 (if (or (= sl cl) (= sl 0)) sine 0)) (d1 (if (or (= sl cl) (= sl 1)) sine 0))
         (d2 (if (or (= sl cl) (= sl 2)) sine 0)) (d3 (if (or (= sl cl) (= sl 3)) sine 0))
         (cosv (let ((hit -1))
                 (when (= (ldb (byte 3 2) vd) (ldb (byte 3 2) vs))
                   (dotimes (i %n) (when (and (< hit 0) (= (vfpu-lane vd %n i) vs)) (setq hit i))))
                 (if (< hit 0) (vfpu-cos x) (vfpu-cos (vfpu-pick hit d0 d1 d2 d3))))))
    (dotimes (i %n)
      (if (= i cl)
          (setf (vfr (vfpu-lane vd %n i)) cosv)
          (vfpu-dst cpu vd %n i (vfpu-pick i d0 d1 d2 d3))))
    (vfpu-eat cpu)))

;;; ---- exponents ----------------------------------------------------------------------------
;;; VLGB VWBN VSBN VSBZ act on a single (vs through the S prefix; a swizzle past x a zero for VLGB and
;;; VWBN) [PPSSPP] Int_Vlgb, Int_Vwbn, Int_Vsbn, Int_Vsbz

;; VLGB: the unbiased exponent as a single (an infinity or NaN kept, a zero or denormal -inf)
(defmips vlgb.s (:only :allegrex) (:asm "vlgb.s" vd vs) (:doc "Vector Log Binary")
  (let* ((x (vfpu-src cpu (vfc 0) vs 1 0)) (e (ldb (byte 8 23) x)))
    (vfpu-out 1 (cond ((vfpu-past (vfc 0) 1 0) 0) ((= e 255) x) ((= e 0) #xFF800000)
                      (t (int-to-f :f32 :rne (- e 127)))))))
;; VWBN: the exponent field set to vwrap, the significand (its hidden one included) shifted right by the
;; exponent's rise or left by its fall (the difference's low four bits), what leaves the 23-bit field
;; dropped; an infinity, NaN, zero or denormal ORs vwrap into its field as it is
(defmips vwbn.s (:only :allegrex) (:asm "vwbn.s" vd vs vwrap) (:doc "Vector Wrap Binary")
  (let* ((x (vfpu-src cpu (vfc 0) vs 1 0)) (pe (ldb (byte 8 23) x)) (m (logior (ldb (byte 23 0) x) #x800000)))
    (vfpu-out 1 (cond ((vfpu-past (vfc 0) 1 0) 0)
                      ((or (= pe 255) (= pe 0)) (logior x (ash vwrap 23)))
                      (t (let ((m2 (if (> vwrap pe) (ash m (- (logand (- vwrap pe) 15))) (wrap 32 (ash m (logand (- pe vwrap) 15))))))
                           (logior (logand x #x80000000) (logand m2 #x7FFFFF) (ash vwrap 23))))))))
;; VSBN: the exponent field set to 127 + the word vt (through the T prefix), a zero, denormal, infinity
;; or NaN kept
(defmips vsbn.s (:only :allegrex) (:asm "vsbn.s" vd vs vt) (:doc "Vector Scale Binary")
  (let* ((x (vfpu-src cpu (vfc 0) vs 1 0)) (e (logand (+ 127 (vfpu-src cpu (vfc 1) vt 1 0)) #xFF))
         (prev (logand x #x7F800000)))
    (vfpu-out 1 (if (or (= prev 0) (= prev #x7F800000)) x (logior (logand x #x807FFFFF) (ash e 23))))))
;; VSBZ: the significand with the exponent of one, a NaN, zero or denormal kept
(defmips vsbz.s (:only :allegrex) (:asm "vsbz.s" vd vs) (:doc "Vector Scale Binary to Zero")
  (let ((x (vfpu-src cpu (vfc 0) vs 1 0)))
    (vfpu-out 1 (if (or (fnan-p :f32 x) (= (logand x #x7F800000) 0)) x (logior (ash 127 23) (ldb (byte 23 0) x))))))

;;; ---- not described yet ------------------------------------------------------------------
;;; Every VFPU instruction of the table is described; one a later table adds is refused by name
;;; (+alx-why-vfpu-todo+) until it is.

(defmacro define-vfpu-undescribed ()
  (let ((have (mapcar #'insn-name (isa-insn-list 'allegrex))))
    `(progn
       ,@(loop for name in (remove-duplicates (mapcar #'first (mips-encodings :allegrex)))
               unless (member name have)
                 collect `(defmips ,name (:only :allegrex) (:doc "(not described yet)")
                            (alx-refuse +alx-why-vfpu-todo+))))))
(define-vfpu-undescribed)
