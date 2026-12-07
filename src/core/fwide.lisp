;;;; fwide.lisp - the elementary functions on :ext144, to about 2^-120, for an ISA to round once to its format.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An ISA whose manual gives a function only an accuracy (the x87's FSIN,
;;;; FCOS, FPTAN, FPATAN, F2XM1, FYL2X and FYL2XP1: within 1 ulp, [SDM]
;;;; Vol. 1, "Transcendental Instruction Accuracy" *(unverified: the kit pins
;;;; Vol. 2)*) computes it here in :ext144 (src/core/float.lisp: the x87's
;;;; layout with a 128-bit significand), then rounds the value once to its
;;;; own format with the primitives (FCVT, its rounding mode, its flags).
;;;; What is the ISA's stays with it: the reduction of the operand (the
;;;; x87's 66-bit pi), the special operands, the ranges, the flags.
;;;;
;;;; Each function is a series in Horner's form over the operand reduced to
;;;; where its terms fall fast, every operation rounded to nearest even at
;;;; 128 bits: the error is a few units of 2^-127 relative, far below the
;;;; 2^-64 of a result. The coefficients are the series' own (1/n!,
;;;; 1/(2k+1)), rounded at expansion from their integers (WIDE-RATIO); pi
;;;; and ln 2 are their digits, from GNU MPFR [MPFR], 200 bits.
;;;;
;;;; The last operation of a value an ISA rounds is rounded to odd (WIDE-ODD:
;;;; toward zero, its last bit set when inexact). Then the ISA's one rounding
;;;; to 64 bits (or fewer) is that of the exact value in every mode: a result
;;;; 128 bits wide rounded to odd keeps the side of every 64-bit value and
;;;; midpoint the exact one is on [BOLDO08]. Where a
;;;; function is the operand and a tail far below it (the sine of a small
;;;; operand is the operand less a little), the tail's sign alone decides a
;;;; directed rounding, so a tail that underflow loses is kept as the least
;;;; denormal of its sign (WIDE-TAIL).

(in-package :core)

;;; ---- values and constants ----------------------------------------------------------------

(deftype wide () '(unsigned-byte 144))

(defmacro wadd (a b) `(fadd :ext144 :rne ,a ,b))
(defmacro wsub (a b) `(fsub :ext144 :rne ,a ,b))
(defmacro wmul (a b) `(fmul :ext144 :rne ,a ,b))
(defmacro wdiv (a b) `(fdiv :ext144 :rne ,a ,b))
(defmacro wsqrt (a) `(fsqrt :ext144 :rne ,a))

(defmacro wide-odd (op &rest args)
  "the :ext144 primitive OP on ARGS rounded to odd: toward zero, the last bit set when it is inexact"
  (let ((vars (loop for a in args collect (gensym "A"))) (r (gensym "R")))
    `(let* (,@(mapcar #'list vars args) (,r (,op :ext144 :rtz ,@vars)))
       (if (= (logand (fflags ,op :ext144 :rtz ,@vars) +fflag-inexact+) 0) ,r (logior ,r 1)))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun wide-ratio (num den)
    "the :ext144 bits of NUM/DEN (integers, DEN > 0, the quotient normal and nonzero), rounded to nearest
     (a tie, which no coefficient here is, up)"
    (let* ((n (abs num))
           ;; e: the exponent of the quotient's leading bit
           (e0 (- (integer-length n) (integer-length den)))
           (e (if (if (>= e0 0) (< n (ash den e0)) (< (ash n (- e0)) den)) (- e0 1) e0))
           (s (- 127 e))
           (q (if (>= s 0)
                  (floor (+ (ash n (+ s 1)) den) (* 2 den))
                  (floor (+ n (ash den (- -1 s))) (ash den (- s))))))
      (when (= q (ash 1 128)) (setq q (ash 1 127) e (+ e 1)))
      (logior (ash (if (< num 0) 1 0) 143) (ash (+ e 16383) 128) q)))
  (defun wide-factorial (n) (if (< n 2) 1 (* n (wide-factorial (- n 1))))))

(defmacro wide-const (num &optional (den 1))
  "NUM/DEN as :ext144 bits, rounded to nearest at expansion"
  (wide-ratio num den))

;; [MPFR] mpfr_const_pi and mpfr_const_log2 at 256 bits, printed in hex toward zero: the 200 bits after
;; the point rounded once to 128 (their digits past the 128th are no tie)
(defconstant +wide-pi+ (wide-ratio #x3243F6A8885A308D313198A2E03707344A4093822299F31D008 (ash 1 200)))
(defconstant +wide-ln2+ (wide-ratio #xB17217F7D1CF79ABC9E3B39803F2F6AF40F343267298B62D8A (ash 1 200)))
(defconstant +wide-one+ (wide-ratio 1 1))

(defmacro wide-pi/2 () (wide-ratio #x3243F6A8885A308D313198A2E03707344A4093822299F31D008 (ash 1 201)))

(defmacro wide-horner (z &rest coefs)
  "COEF0 + Z (COEF1 + Z (COEF2 + ...)): the polynomial in Z of the constants COEFS, lowest first"
  (if (null (cdr coefs))
      (car coefs)
      `(wadd ,(car coefs) (wmul ,z (wide-horner ,z ,@(cdr coefs))))))

(defmacro wide-series (z n coef)
  "the sum over k from 0 to N-1 of c(k) Z^k in Horner's form; COEF is a symbol: :sin (-1)^(k+1)/(2k+3)!,
   :cos (-1)^(k+1)/(2k+2)!, :atan (-1)^(k+1)/(2k+3), :atanh 1/(2k+3), :exp 1/(k+2)!"
  (let ((z2 (gensym "Z")))
    `(let ((,z2 ,z))
       (wide-horner ,z2
                    ,@(loop for k below n
                            collect (let ((sg (if (evenp k) -1 1)))
                                      (ecase coef
                                        (:sin (wide-ratio sg (wide-factorial (+ (* 2 k) 3))))
                                        (:cos (wide-ratio sg (wide-factorial (+ (* 2 k) 2))))
                                        (:atan (wide-ratio sg (+ (* 2 k) 3)))
                                        (:atanh (wide-ratio 1 (+ (* 2 k) 3)))
                                        (:exp (wide-ratio 1 (wide-factorial (+ k 2)))))))))))

(defun wide-tail (tail sign)
  "TAIL, a part of a value far below the rest whose sign is SIGN; when underflow lost it (a zero, or the
   other sign: the difference of two tails that underflowed), the least denormal of SIGN"
  (declare (type wide tail) (type u1 sign))
  (if (or (fzero-p :ext144 tail) (/= (fsign :ext144 tail) sign)) (logior (ash (wrap 256 sign) 143) 1) tail))

(defun wide-plus-tail (h tail sign)
  "H and its TAIL (of sign SIGN, far below H), rounded to odd; H itself where H is so small (at the foot
   of the denormals) that the tail would take it to zero or past it: H is rounded to odd there, and every
   value that small rounds alike in a format of 64 bits"
  (declare (type wide h tail) (type u1 sign))
  (let ((r (wide-odd fadd h (wide-tail tail sign))))
    (if (or (fzero-p :ext144 r) (/= (fsign :ext144 r) (fsign :ext144 h))) h r)))

(defun wide-lead-exp (x)
  "the exponent of the leading bit of the finite nonzero X"
  (declare (type wide x))
  (+ (funit-exp :ext144 x) (integer-length (fsig :ext144 x)) -1))

(defun wide-scale (x n)
  "the finite X times 2^N, exact (the product in range)"
  (declare (type wide x) (type (signed-byte 32) n))
  (if (fzero-p :ext144 x)
      x
      (fround-parts :ext144 :rne (fsign :ext144 x) (+ (funit-exp :ext144 x) n) (fsig :ext144 x))))

;;; ---- sine, cosine, tangent of a reduced operand ------------------------------------------
;;; R: |R| <= pi/4 (and a little more); z = R^2 <= 0.62. The first term left out is below 2^-134 of the
;;; value: R^31/31! for the sine, R^32/32! for the cosine.

(defun wide-sin-tail (r)
  "sin(R) - R"
  (declare (type wide r))
  (let ((z (wmul r r)))
    (wide-tail (wmul (wmul r z) (wide-series z 15 :sin)) (- 1 (fsign :ext144 r)))))

(defun wide-cos-tail (r)
  "cos(R) - 1"
  (declare (type wide r))
  (let ((z (wmul r r)))
    (wide-tail (wmul z (wide-series z 15 :cos)) 1)))

(defun wide-sin (r)
  "sin(R), rounded to odd"
  (declare (type wide r))
  (if (fzero-p :ext144 r) r (wide-plus-tail r (wide-sin-tail r) (- 1 (fsign :ext144 r)))))

(defun wide-cos (r)
  "cos(R), rounded to odd"
  (declare (type wide r))
  (if (fzero-p :ext144 r) +wide-one+ (wide-odd fadd +wide-one+ (wide-cos-tail r))))

(defun wide-tan (r)
  "tan(R), rounded to odd: R and the tail (sin R - R cos R) / cos R, from the tails of both, which keeps
   its precision as R goes to 0"
  (declare (type wide r))
  (if (fzero-p :ext144 r)
      r
      (let* ((s (wide-sin-tail r)) (c (wide-cos-tail r))
             (tail (wdiv (wsub s (wmul r c)) (wadd +wide-one+ c))))
        (wide-plus-tail r tail (fsign :ext144 r)))))

(defun wide-cot (r)
  "cot(R) (R not 0), rounded to odd: 1/R and the tail (R cos R - sin R) / (R sin R)"
  (declare (type wide r))
  (let* ((s (wide-sin-tail r)) (c (wide-cos-tail r))
         (tail (wdiv (wsub (wmul r c) s) (wmul r (wadd r s)))))
    (wide-odd fadd (wide-odd fdiv +wide-one+ r) (wide-tail tail (- 1 (fsign :ext144 r))))))

;;; ---- arctangent --------------------------------------------------------------------------

(defun wide-atan-small (t0)
  "atan(T0) for |T0| <= 0.2, rounded to odd: T0^59/59 left out, below 2^-135 of the value"
  (declare (type wide t0))
  (let ((z (wmul t0 t0)))
    (if (fzero-p :ext144 t0)
        t0
        (wide-plus-tail t0 (wmul (wmul t0 z) (wide-series z 28 :atan)) (- 1 (fsign :ext144 t0))))))

(defun wide-atan-unit (t0)
  "atan(T0) for 0 <= T0 <= 1: halved twice past 0.2 (atan t = 2 atan(t / (1 + sqrt(1 + t^2))), which
   takes 1 to tan(pi/16) < 0.2)"
  (declare (type wide t0))
  (if (= (fle :ext144 t0 (wide-const 1 5)) 1)
      (wide-atan-small t0)
      (let* ((v1 (wdiv t0 (wadd +wide-one+ (wsqrt (wadd +wide-one+ (wmul t0 t0))))))
             (v2 (wdiv v1 (wadd +wide-one+ (wsqrt (wadd +wide-one+ (wmul v1 v1)))))))
        (wide-scale (wide-atan-small v2) 2))))

(defun wide-atan2 (y x)
  "the angle of the point (X, Y), both finite and not zero: atan(Y/X) in the quadrant of the signs,
   from -pi to pi, rounded to odd"
  (declare (type wide y x))
  (let* ((a (fabs :ext144 y)) (b (fabs :ext144 x))
         (th (if (= (fle :ext144 a b) 1)
                 (wide-atan-unit (wide-odd fdiv a b))
                 (wide-odd fsub (wide-pi/2) (wide-atan-unit (wide-odd fdiv b a)))))
         (th2 (if (= (fsign :ext144 x) 1) (wide-odd fsub +wide-pi+ th) th)))
    (if (= (fsign :ext144 y) 1) (fneg :ext144 th2) th2)))

;;; ---- 2^x - 1 -----------------------------------------------------------------------------

(defun wide-exp2m1 (x)
  "2^X - 1 for |X| <= 1, rounded to odd: z = X ln 2, z + z^2 (1/2! + z/3! + ...), z^32/33! left out"
  (declare (type wide x))
  (if (fzero-p :ext144 x)
      x
      (let* ((z (wide-odd fmul x +wide-ln2+)) (z2 (wmul z z)))
        (wide-odd fadd z (wide-tail (wmul z2 (wide-series z 31 :exp)) 0)))))

;;; ---- logarithms --------------------------------------------------------------------------
;;; ln(m) = 2 atanh(s), s = (m - 1)/(m + 1): 2s + 2s^3/3 + 2s^5/5 ..., |s| <= 0.2 here (s^59/59 left out)

(defun wide-ln-of (s)
  "2 atanh(S), |S| <= 0.2"
  (declare (type wide s))
  (if (fzero-p :ext144 s)
      s
      (let ((z (wmul s s)))
        (wadd (wide-scale s 1) (wide-tail (wide-scale (wmul (wmul s z) (wide-series z 28 :atanh)) 1)
                                          (fsign :ext144 s))))))

(defun wide-log2 (x)
  "log2(X) for a finite X > 0, rounded to odd: X = m 2^e with m in [1, 1.5] or (0.75, 1), e + ln(m)/ln 2"
  (declare (type wide x))
  (let* ((e0 (wide-lead-exp x))
         (m0 (wide-scale x (- e0)))
         (up (flt :ext144 (wide-const 3 2) m0))
         (e (if (= up 1) (+ e0 1) e0))
         (m (if (= up 1) (wide-scale m0 -1) m0))
         (s (wdiv (wsub m +wide-one+) (wadd m +wide-one+))))
    (wide-odd fadd (int-to-f :ext144 :rne e) (wdiv (wide-ln-of s) +wide-ln2+))))

(defun wide-log2p1 (x)
  "log2(1 + X) for |X| <= 1 - sqrt(2)/2, rounded to odd: s = X/(2 + X)"
  (declare (type wide x))
  (if (fzero-p :ext144 x)
      x
      (wide-odd fdiv (wide-ln-of (wdiv x (wadd (wide-const 2) x))) +wide-ln2+)))
