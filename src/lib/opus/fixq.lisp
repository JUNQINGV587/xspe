;;;; fixq.lisp - the fixed-point primitives of the Opus reference decoder, with exact widths.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [RFC6716] 1.1 writes a fixed-point value as Qn: an integer that stands
;;;; for itself times 2^-n. The decoder of Appendix A, in its fixed-point
;;;; build, computes with a small set of primitives on 16-bit and 32-bit
;;;; integers. This file gives each one, named as the reference names it
;;;; (SILK's silk_SMULWB is SMULWB, CELT's MULT16_32_Q15 is MULT16-32-Q15),
;;;; and composed as the reference composes it, so that a decoder made of
;;;; them gives the reference's bits (the maintainer's choice of exactness).
;;;; The tests (tests/lib/opus/fixq.lisp) hold each one to its exact
;;;; rational meaning: SMULWB is floor(a*b/2^16) on all operands.
;;;;
;;;; Widths. A C cast to opus_int16 or opus_int32 in the reference is a
;;;; checked narrowing here (FIT), not a wrap: the RFC 8251 changes (6, 7)
;;;; show the wraps of the reference to be bugs, so a value that does not
;;;; fit traps in the tests. Only the wraps that the reference asks for by
;;;; name (silk_*_ovflw, the masks of a word's halves) wrap here.
;;;;
;;;; C's >> of a negative value is the arithmetic shift, floor(a/2^n):
;;;; ASH. C's / truncates: TRUNCATE.
;;;;
;;;; References (Appendix A of [RFC6716]): celt/fixed_generic.h (the
;;;; MULT* and SHR*/SHL* macros), celt/mathops.h and mathops.c (celt_ilog2,
;;;; celt_log2, celt_exp2, celt_rcp, celt_sqrt, celt_rsqrt_norm,
;;;; celt_cos_norm, frac_div32, isqrt32), celt/arch.h (the types: opus_val16
;;;; and celt_norm are 16 bits, opus_val32, celt_sig and celt_ener 32;
;;;; DB_SHIFT 10, SIG_SHIFT 12, arch.h lines 95-110 of the fixed build),
;;;; silk/macros.h, silk/SigProc_FIX.h, silk/Inlines.h, silk/lin2log.c and
;;;; silk/log2lin.c.

(in-package :lib.opus)

;;; ---- widths ----------------------------------------------------------------------------

;; (fit type x): X held to TYPE, a checked narrowing (ctil traps where it does not fit)
(defmacro fit (type x)
  (let ((v (gensym "V")))
    `(let ((,v ,x)) (declare (type ,type ,v)) ,v)))

(defconstant db-shift 10)       ; arch.h: the log energies are Q10
(defconstant sig-shift 12)      ; arch.h: the CELT signal is Q12 (a sample of 1.0 is 2^27)

;;; ---- CELT: celt/fixed_generic.h -----------------------------------------------------------

(defun shl16 (a shift)
  "SHL16: a*2^shift, 16 bits"
  (declare (type s16 a) (type (integer 0 15) shift))
  (fit s16 (ash a shift)))

(defun shl32 (a shift)
  "SHL32 (and SHL): a*2^shift, 32 bits"
  (declare (type s32 a) (type (integer 0 31) shift))
  (fit s32 (ash a shift)))

(defun shr32 (a shift)
  "SHR32 (and SHR, SHR16): floor(a/2^shift)"
  (declare (type s32 a) (type (integer 0 31) shift))
  (ash a (- shift)))

(defun pshr32 (a shift)
  "PSHR32 (and PSHR): a/2^shift rounded, a half up"
  (declare (type s32 a) (type (integer 0 31) shift))
  (ash (fit s32 (+ a (ash (ash 1 shift) -1))) (- shift)))

(defun vshr32 (a shift)
  "VSHR32: a shift right by SHIFT, left by -SHIFT where it is negative"
  (declare (type s32 a) (type (integer -31 31) shift))
  (if (> shift 0) (ash a (- shift)) (fit s32 (ash a (- shift)))))

(defun round16 (x shift)
  "ROUND16: PSHR32 held to 16 bits"
  (declare (type s32 x) (type (integer 0 31) shift))
  (fit s16 (pshr32 x shift)))

(defun extract16 (x)
  "EXTRACT16: a 32-bit value that fits 16 bits"
  (declare (type s32 x))
  (fit s16 x))

(defun add16 (a b)
  "ADD16: the 16-bit sum of two 16-bit values"
  (declare (type s16 a b))
  (fit s16 (+ a b)))

(defun sub16 (a b)
  "SUB16: the difference of two 16-bit values (the reference does not narrow it)"
  (declare (type s16 a b))
  (- a b))

(defun add32 (a b)
  "ADD32: the 32-bit sum"
  (declare (type s32 a b))
  (fit s32 (+ a b)))

(defun sub32 (a b)
  "SUB32: the 32-bit difference"
  (declare (type s32 a b))
  (fit s32 (- a b)))

(defun mult16-16 (a b)
  "MULT16_16: the 32-bit product of two 16-bit values"
  (declare (type s16 a b))
  (* a b))

(defun mult16-16-16 (a b)
  "MULT16_16_16: the product of two 16-bit values, kept by a 16-bit caller"
  (declare (type s16 a b))
  (* a b))

(defun mac16-16 (c a b)
  "MAC16_16: c + a*b, 32 bits"
  (declare (type s32 c) (type s16 a b))
  (fit s32 (+ c (* a b))))

(defun mult16-16su (a b)
  "MULT16_16SU: a signed 16-bit value times an unsigned one"
  (declare (type s16 a) (type u16 b))
  (* a b))

(defun mult16-16-q11-32 (a b)
  "MULT16_16_Q11_32: floor(a*b/2^11)"
  (declare (type s16 a b))
  (ash (* a b) -11))
(defun mult16-16-q13 (a b)
  "MULT16_16_Q13: floor(a*b/2^13)"
  (declare (type s16 a b))
  (ash (* a b) -13))
(defun mult16-16-q14 (a b)
  "MULT16_16_Q14: floor(a*b/2^14)"
  (declare (type s16 a b))
  (ash (* a b) -14))
(defun mult16-16-q15 (a b)
  "MULT16_16_Q15: floor(a*b/2^15)"
  (declare (type s16 a b))
  (ash (* a b) -15))

(defun mult16-16-p13 (a b)
  "MULT16_16_P13: a*b/2^13 rounded, a half up"
  (declare (type s16 a b))
  (ash (+ 4096 (* a b)) -13))
(defun mult16-16-p14 (a b)
  "MULT16_16_P14: a*b/2^14 rounded, a half up"
  (declare (type s16 a b))
  (ash (+ 8192 (* a b)) -14))
(defun mult16-16-p15 (a b)
  "MULT16_16_P15: a*b/2^15 rounded, a half up"
  (declare (type s16 a b))
  (ash (+ 16384 (* a b)) -15))

;; the 32-bit operand B as its halves: its high 16 bits (signed) and low 16 bits (unsigned)
(defmacro hi16 (b) `(ash ,b -16))
(defmacro lo16 (b) `(logand ,b #xFFFF))

(defun mult16-32-q16 (a b)
  "MULT16_32_Q16: a*hi(b) + floor(a*lo(b)/2^16), which is floor(a*b/2^16)"
  (declare (type s16 a) (type s32 b))
  (add32 (mult16-16 a (hi16 b)) (ash (mult16-16su a (lo16 b)) -16)))

(defun mult16-32-q15 (a b)
  "MULT16_32_Q15: 2*a*hi(b) + floor(a*lo(b)/2^15), which is floor(a*b/2^15)"
  (declare (type s16 a) (type s32 b))
  (add32 (shl32 (mult16-16 a (hi16 b)) 1) (ash (mult16-16su a (lo16 b)) -15)))

(defun mac16-32-q15 (c a b)
  "MAC16_32_Q15: c + a*floor(b/2^15) + floor(a*(b mod 2^15)/2^15), which is c + floor(a*b/2^15)"
  (declare (type s32 c b) (type s16 a))
  (add32 c (add32 (mult16-16 a (ash b -15)) (ash (mult16-16 a (logand b #x7FFF)) -15))))

(defun mult32-32-q31 (a b)
  "MULT32_32_Q31: a*b/2^31 from three of the four products of the halves (the
   product of the two low halves is left out), each part floored on its own"
  (declare (type s32 a b))
  (add32 (add32 (shl32 (mult16-16 (hi16 a) (hi16 b)) 1)
                (ash (mult16-16su (hi16 a) (lo16 b)) -15))
         (ash (mult16-16su (hi16 b) (lo16 a)) -15)))

;; (horner16 n c0 c1 ... ck): c0 + n*(c1 + n*(... + n*ck)) with each product MULT16_16_Q15 and each sum
;; ADD16, the polynomials of mathops.h and mathops.c
(defmacro horner16 (n c &rest cs)
  (if cs `(add16 ,c (fit s16 (mult16-16-q15 ,n (horner16 ,n ,@cs)))) c))

(defun frac-mul16 (a b)
  "FRAC_MUL16 (mathops.h): a*b/2^15 rounded, a half up"
  (declare (type s16 a b))
  (ash (+ 16384 (* a b)) -15))

;;; ---- CELT: celt/mathops.h, mathops.c --------------------------------------------------------

(defun ec-ilog (x)
  "EC_ILOG (celt/ecintrin.h): the bits of X, 0 for 0"
  (declare (type u32 x))
  (integer-length x))

(defun celt-ilog2 (x)
  "celt_ilog2: floor(log2(x)), X > 0"
  (declare (type (integer 1 #x7FFFFFFF) x))
  (- (integer-length x) 1))

(defun celt-zlog2 (x)
  "celt_zlog2: celt_ilog2, 0 for X <= 0"
  (declare (type s32 x))
  (if (<= x 0) 0 (celt-ilog2 x)))

(defun isqrt32 (val)
  "isqrt32: floor(sqrt(val)), exact (mathops.c), VAL > 0"
  (declare (type u32 val))
  (let* ((g 0) (bshift (ash (- (ec-ilog val) 1) -1)) (b (ash 1 bshift)))
    (declare (type u32 g b) (type (integer -1 15) bshift))
    (loop
      (let ((tt (wrap 32 (ash (+ (ash g 1) b) bshift))))
        (when (<= tt val)
          (setq g (+ g b) val (- val tt))))
      (setq b (ash b -1) bshift (- bshift 1))
      (when (< bshift 0) (return)))
    g))

(defun celt-rcp (x)
  "celt_rcp: 2^31/x approximated, X > 0 (Q15 in, Q16 out): a linear guess
   and two Newton steps, relative error below 7.05346E-5 (the reference's comment)"
  (declare (type (integer 1 #x7FFFFFFF) x))
  (let* ((i (celt-ilog2 x))
         (n (fit s16 (- (vshr32 x (- i 15)) 32768)))
         (r (add16 30840 (fit s16 (mult16-16-q15 -15420 n)))))
    (declare (type s16 n r))
    (setq r (fit s16 (sub16 r (fit s16 (mult16-16-q15 r (add16 (fit s16 (mult16-16-q15 r n))
                                                                (add16 r -32768)))))))
    (setq r (fit s16 (sub16 r (add16 1 (fit s16 (mult16-16-q15 r (add16 (fit s16 (mult16-16-q15 r n))
                                                                         (add16 r -32768))))))))
    (vshr32 r (- i 16))))

(defun celt-div (a b)
  "celt_div: a/b as MULT32_32_Q31(a, celt_rcp(b))"
  (declare (type s32 a) (type (integer 1 #x7FFFFFFF) b))
  (mult32-32-q31 a (celt-rcp b)))

(defun frac-div32 (a b)
  "frac_div32: a/b in Q31, B > 0, from a 16-bit reciprocal and one correction"
  (declare (type s32 a) (type (integer 1 #x7FFFFFFF) b))
  (let* ((shift (- (celt-ilog2 b) 29))
         (a (fit s32 (vshr32 a shift)))
         (b (fit s32 (vshr32 b shift)))
         (rcp (round16 (celt-rcp (round16 b 16)) 3))
         (result (shl32 (mult16-32-q15 rcp a) 2))
         (rem (sub32 a (mult32-32-q31 result b))))
    (declare (type s32 a b result rem) (type s16 rcp))
    (add32 result (shl32 (mult16-32-q15 rcp rem) 2))))

(defun celt-rsqrt-norm (x)
  "celt_rsqrt_norm: 1/sqrt(x) for X in [0.25,1) (Q16 in, Q14 out): a quadratic
   guess and one second-order Householder step, relative error below 1.04956E-4"
  (declare (type (integer 16384 65535) x))
  (let* ((n (fit s16 (- x 32768)))
         (r (add16 23557 (fit s16 (mult16-16-q15 n (add16 -13490 (fit s16 (mult16-16-q15 n 6713)))))))
         (r2 (fit s16 (mult16-16-q15 r r)))
         (y (shl16 (fit s16 (sub16 (add16 (fit s16 (mult16-16-q15 r2 n)) r2) 16384)) 1)))
    (declare (type s16 n r r2 y))
    (add16 r (fit s16 (mult16-16-q15 r (fit s16 (mult16-16-q15 y (fit s16 (sub16 (fit s16 (mult16-16-q15 y 12288))
                                                                                    16384)))))))))

(defun celt-sqrt (x)
  "celt_sqrt: sqrt(x), QX in and QX/2 out, a polynomial on the normalized value"
  (declare (type (integer 0 #x7FFFFFFF) x))
  (if (= x 0)
      0
      (let* ((k (- (ash (celt-ilog2 x) -1) 7))
             (x (fit s32 (vshr32 x (* 2 k))))
             (n (fit s16 (- x 32768)))
             (rt (horner16 n 23175 11561 -3011 1699 -664)))
        (declare (type s32 x) (type s16 n))
        (vshr32 rt (- 7 k)))))

(defun celt-cos-pi-2 (x)
  "_celt_cos_pi_2: cos(pi/2 * x/2^15) in Q15 for X in [0,2^15)"
  (declare (type s16 x))
  (let ((x2 (fit s16 (mult16-16-p15 x x))))
    (add16 1 (fit s16 (min 32766 (add32 (sub16 32767 x2)
                                        (mult16-16-p15 x2 (fit s16 (add32 -7651 (mult16-16-p15 x2 (fit s16 (add32 8277 (mult16-16-p15 -626 x2)))))))))))))

(defun celt-cos-norm (x)
  "celt_cos_norm: cos(pi/2 * x/2^16) in Q15, X taken modulo 2^17"
  (declare (type s32 x))
  (let ((x (logand x #x1FFFF)))
    (declare (type (integer 0 #x1FFFF) x))
    (when (> x #x10000) (setq x (- #x20000 x)))
    (if (/= (logand x #x7FFF) 0)
        (if (< x #x8000)
            (celt-cos-pi-2 x)
            (- (celt-cos-pi-2 (- 65536 x))))
        (cond ((/= (logand x #xFFFF) 0) 0)
              ((/= (logand x #x1FFFF) 0) -32767)
              (t 32767)))))

(defun celt-log2 (x)
  "celt_log2: log2(x) in Q(DB_SHIFT), -32767 for 0: a polynomial on the
   normalized value"
  (declare (type s32 x))
  (if (= x 0)
      -32767
      (let* ((i (celt-ilog2 x))
             (n (fit s16 (- (vshr32 x (- i 15)) 32768 16384)))
             (frac (horner16 n (+ -6801 (ash 1 (- 13 db-shift))) 15746 -5217 2545 -1401)))
        (declare (type s16 n frac))
        (fit s16 (+ (shl16 (- i 13) db-shift) (ash frac (- (- 14 db-shift))))))))

(defun celt-exp2 (x)
  "celt_exp2: 2^x, X in Q10, the result in Q16 (#x7F000000 above 2^15, 0 below 2^-15)"
  (declare (type s16 x))
  (let ((integer (ash x -10)))
    (cond ((> integer 14) #x7F000000)
          ((< integer -15) 0)
          (t (let* ((frac (shl16 (fit s16 (- x (shl16 integer 10))) 4))
                    (frac (horner16 frac 16383 22804 14819 10204)))
               (declare (type s16 frac))
               (vshr32 frac (- (- integer) 2)))))))

;;; ---- SILK: silk/macros.h, silk/SigProc_FIX.h ---------------------------------------------------

(defun smulwb (a b)
  "silk_SMULWB: (a * b16) / 2^16, the low 16 bits of B taken as signed"
  (declare (type s32 a) (type s16 b))
  (+ (* (ash a -16) b) (ash (* (logand a #xFFFF) b) -16)))

(defun smlawb (a b c)
  "silk_SMLAWB: a + SMULWB(b, c)"
  (declare (type s32 a b) (type s16 c))
  (fit s32 (+ a (smulwb b c))))

(defun smulwt (a b)
  "silk_SMULWT: (a * (b >> 16)) / 2^16"
  (declare (type s32 a b))
  (+ (* (ash a -16) (ash b -16)) (ash (* (logand a #xFFFF) (ash b -16)) -16)))

(defun smlawt (a b c)
  "silk_SMLAWT: a + SMULWT(b, c)"
  (declare (type s32 a b c))
  (fit s32 (+ a (smulwt b c))))

(defun smulbb (a b)
  "silk_SMULBB: the product of two 16-bit values"
  (declare (type s16 a b))
  (* a b))

(defun smlabb (a b c)
  "silk_SMLABB: a + b*c, B and C 16 bits"
  (declare (type s32 a) (type s16 b c))
  (fit s32 (+ a (* b c))))

(defun smulbt (a b)
  "silk_SMULBT: a16 * (b >> 16)"
  (declare (type s16 a) (type s32 b))
  (* a (ash b -16)))

(defun smlabt (a b c)
  "silk_SMLABT: a + b16 * (c >> 16)"
  (declare (type s32 a c) (type s16 b))
  (fit s32 (+ a (* b (ash c -16)))))

(defun smultt (a b)
  "silk_SMULTT: (a >> 16) * (b >> 16)"
  (declare (type s32 a b))
  (* (ash a -16) (ash b -16)))

(defun rshift-round (a shift)
  "silk_RSHIFT_ROUND: a/2^shift rounded, a half up (SHIFT > 0)"
  (declare (type s32 a) (type (integer 1 31) shift))
  (if (= shift 1)
      (+ (ash a -1) (logand a 1))
      (ash (+ (ash a (- 1 shift)) 1) -1)))

(defun rshift-round64 (a shift)
  "silk_RSHIFT_ROUND64: the same on 64 bits"
  (declare (type s64 a) (type (integer 1 63) shift))
  (if (= shift 1)
      (+ (ash a -1) (logand a 1))
      (ash (+ (ash a (- 1 shift)) 1) -1)))

(defun smulww (a b)
  "silk_SMULWW: SMULWB(a, b) + a*RSHIFT_ROUND(b, 16), which is (a*b)/2^16"
  (declare (type s32 a b))
  (fit s32 (+ (smulwb a (sext 16 b)) (* a (rshift-round b 16)))))

(defun smlaww (a b c)
  "silk_SMLAWW: a + SMULWW(b, c)"
  (declare (type s32 a b c))
  (fit s32 (+ (smlawb a b (sext 16 c)) (* b (rshift-round c 16)))))

(defun smull (a b)
  "silk_SMULL: the 64-bit product"
  (declare (type s32 a b))
  (* a b))

(defun smmul (a b)
  "silk_SMMUL: the high 32 bits of the 64-bit product"
  (declare (type s32 a b))
  (ash (* a b) -32))

(defun sat16 (a)
  "silk_SAT16 (and CELT's SATURATE16 of 32767): A clamped to 16 bits"
  (declare (type s64 a))
  (sats 16 a))

(defun add-sat16 (a b)
  "silk_ADD_SAT16: the sum clamped to 16 bits"
  (declare (type s16 a b))
  (sats 16 (+ a b)))

(defun add-sat32 (a b)
  "silk_ADD_SAT32: the sum clamped to 32 bits"
  (declare (type s32 a b))
  (sats 32 (+ a b)))

(defun sub-sat32 (a b)
  "silk_SUB_SAT32: the difference clamped to 32 bits"
  (declare (type s32 a b))
  (sats 32 (- a b)))

(defun silk-limit (a limit1 limit2)
  "silk_LIMIT: A clamped between the two limits, in either order"
  (declare (type s64 a limit1 limit2))
  (if (> limit1 limit2)
      (cond ((> a limit1) limit1) ((< a limit2) limit2) (t a))
      (cond ((> a limit2) limit2) ((< a limit1) limit1) (t a))))

(defun lshift-sat32 (a shift)
  "silk_LSHIFT_SAT32: a*2^shift, A first clamped so that the product fits 32 bits"
  (declare (type s32 a) (type (integer 0 31) shift))
  (fit s32 (ash (silk-limit a (ash #x-80000000 (- shift)) (ash #x7FFFFFFF (- shift))) shift)))

(defun silk-clz32 (in)
  "silk_CLZ32: the leading zero bits of the 32-bit word"
  (declare (type s32 in))
  (clz 32 in))

(defun silk-ror32 (a rot)
  "silk_ROR32: the 32-bit word rotated right by ROT (left by -ROT)"
  (declare (type s32 a) (type (integer -31 31) rot))
  (sext 32 (rotr 32 (wrap 32 a) (mod rot 32))))

(defun silk-frac-q7 (in)
  "the frac_Q7 of silk_CLZ_FRAC: the 7 bits after the leading one"
  (declare (type s32 in))
  (logand (silk-ror32 in (- 24 (silk-clz32 in))) #x7F))

(defun silk-sqrt-approx (x)
  "silk_SQRT_APPROX (Inlines.h): sqrt(x), within 2.5% above an output of 120"
  (declare (type s32 x))
  (if (<= x 0)
      0
      (let* ((lz (silk-clz32 x))
             (y (ash (if (logbitp 0 lz) 32768 46214) (- (ash lz -1)))))
        (smlawb y y (fit s16 (smulbb 213 (silk-frac-q7 x)))))))

(defun silk-div32-varq (a32 b32 qres)
  "silk_DIV32_varQ (Inlines.h): (a32 << Qres) / b32, from a 14-bit inverse and
   one refinement (B32 /= 0)"
  (declare (type s32 a32 b32) (type (integer 0 61) qres))
  (let* ((a-headrm (- (silk-clz32 (abs a32)) 1))
         (a32-nrm (fit s32 (ash a32 a-headrm)))
         (b-headrm (- (silk-clz32 (abs b32)) 1))
         (b32-nrm (fit s32 (ash b32 b-headrm)))
         (b32-inv (fit s32 (truncate #x1FFFFFFF (fit s16 (ash b32-nrm -16)))))
         (result (fit s32 (smulwb a32-nrm (fit s16 b32-inv))))
         (lshift 0))
    (declare (type s32 a32-nrm b32-nrm b32-inv result) (type (integer -64 64) lshift))
    ;; "It's OK to overflow because the final value of a32_nrm should always be small"
    (setq a32-nrm (sext 32 (- a32-nrm (wrap 32 (ash (smmul b32-nrm result) 3)))))
    (setq result (smlawb result a32-nrm (fit s16 b32-inv)))
    (setq lshift (- (+ 29 a-headrm) b-headrm qres))
    (cond ((< lshift 0) (lshift-sat32 result (- lshift)))
          ((< lshift 32) (ash result (- lshift)))
          (t 0))))

(defun silk-inverse32-varq (b32 qres)
  "silk_INVERSE32_varQ (Inlines.h): (1 << Qres) / b32 (B32 /= 0, QRES > 0)"
  (declare (type s32 b32) (type (integer 1 61) qres))
  (let* ((b-headrm (- (silk-clz32 (abs b32)) 1))
         (b32-nrm (fit s32 (ash b32 b-headrm)))
         (b32-inv (fit s32 (truncate #x1FFFFFFF (fit s16 (ash b32-nrm -16)))))
         (result (fit s32 (ash b32-inv 16)))
         (err-q32 (fit s32 (ash (- (ash 1 29) (smulwb b32-nrm (fit s16 b32-inv))) 3)))
         (lshift 0))
    (declare (type s32 b32-nrm b32-inv result err-q32) (type (integer -64 64) lshift))
    (setq result (smlaww result err-q32 b32-inv))
    (setq lshift (- 61 b-headrm qres))
    (cond ((<= lshift 0) (lshift-sat32 result (- lshift)))
          ((< lshift 32) (ash result (- lshift)))
          (t 0))))

(defun silk-lin2log (in-lin)
  "silk_lin2log: 128*log2(in), piecewise parabolic (IN > 0)"
  (declare (type (integer 1 #x7FFFFFFF) in-lin))
  (let ((lz (silk-clz32 in-lin)) (frac (silk-frac-q7 in-lin)))
    (+ (ash (- 31 lz) 7) (smlawb frac (* frac (- 128 frac)) 179))))

(defun silk-log2lin (in-log-q7)
  "silk_log2lin: 2^(in/128), piecewise parabolic, 0 below 0 (IN < 3967)"
  (declare (type s32 in-log-q7))
  (if (< in-log-q7 0)
      0
      (let ((out (fit s32 (ash 1 (ash in-log-q7 -7))))
            (frac (logand in-log-q7 #x7F)))
        (declare (type s32 out))
        (if (< in-log-q7 2048)
            (fit s32 (+ out (ash (* out (smlawb frac (smulbb frac (- 128 frac)) -174)) -7)))
            (fit s32 (+ out (* (ash out -7) (smlawb frac (smulbb frac (- 128 frac)) -174))))))))

(defun silk-rand (seed)
  "silk_RAND: the next 32-bit LCG value, 907633515 + seed*196314165 modulo 2^32"
  (declare (type s32 seed))
  (sext 32 (+ 907633515 (* seed 196314165))))
