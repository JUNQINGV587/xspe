;;;; soft.lisp - exact floating point on bit patterns, for the SPU's formats.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SPU's single precision is not IEEE: exponent 255 is an ordinary
;;;; exponent (no infinities or NaNs, the range extends to about 6.8e38),
;;;; denormal operands are zero, results below the smallest normal become +0,
;;;; every result is truncated (rounded toward zero), a zero result is always
;;;; +0, and an overflow saturates to the largest magnitude. Its double
;;;; precision is IEEE 754 with a rounding mode per lane from the FPSCR,
;;;; denormal operands read as (signed) zero and NaN results the default NaN.
;;;;
;;;; Those rules are written here once, on integers: a value is unpacked to
;;;; sign, integer mantissa and binary exponent (value = mant * 2^exp),
;;;; combined exactly (sums keep three guard bits and a sticky bit), and
;;;; rounded back by SF-ROUND. Integers stay below 2^128.
;;;;
;;;; FMT is one of +sf-spu+ (SPU single), +sf-ieee-s+ (IEEE single, for frds)
;;;; and +sf-ieee-d+ (IEEE double). RM is the FPSCR rounding mode encoding:
;;;; 0 nearest even, 1 toward zero, 2 toward +inf, 3 toward -inf.

(in-package :lps3.spu)

(defconstant +sf-spu+ 0)
(defconstant +sf-ieee-s+ 1)
(defconstant +sf-ieee-d+ 2)

(defconstant +rm-near+ 0)
(defconstant +rm-zero+ 1)
(defconstant +rm-up+ 2)
(defconstant +rm-down+ 3)

(defconstant +f64-default-nan+ #x7FF8000000000000)

(defmacro sf-width (fmt) `(if (= ,fmt +sf-ieee-d+) 64 32))
(defmacro sf-prec (fmt) `(if (= ,fmt +sf-ieee-d+) 53 24))
(defmacro sf-bias (fmt) `(if (= ,fmt +sf-ieee-d+) 1023 127))
;; the largest biased exponent of a finite value
(defmacro sf-emax (fmt) `(cond ((= ,fmt +sf-spu+) 255) ((= ,fmt +sf-ieee-s+) 254) (t 2046)))

(defun sf-sign (fmt bits)
  (ldb (byte 1 (1- (sf-width fmt))) bits))

(defun sf-bexp (fmt bits)
  "the biased exponent field"
  (if (= fmt +sf-ieee-d+) (ldb (byte 11 52) bits) (ldb (byte 8 23) bits)))

(defun sf-frac (fmt bits)
  (if (= fmt +sf-ieee-d+) (ldb (byte 52 0) bits) (ldb (byte 23 0) bits)))

(defun sf-mant (fmt bits)
  "the integer mantissa, hidden bit included; 0 for zero and denormals
   (which every SPU operation reads as zero)"
  (if (= (sf-bexp fmt bits) 0)
      0
      (logior (sf-frac fmt bits) (ash 1 (1- (sf-prec fmt))))))

(defun sf-exp (fmt bits)
  "the exponent e with value = mant * 2^e"
  (- (sf-bexp fmt bits) (sf-bias fmt) (1- (sf-prec fmt))))

;; IEEE special values (never true for +sf-spu+)
(defun sf-nan-p (fmt bits)
  (and (/= fmt +sf-spu+) (= (sf-bexp fmt bits) (1+ (sf-emax fmt))) (/= (sf-frac fmt bits) 0)))
(defun sf-inf-p (fmt bits)
  (and (/= fmt +sf-spu+) (= (sf-bexp fmt bits) (1+ (sf-emax fmt))) (= (sf-frac fmt bits) 0)))

(defun sf-inf (fmt sign)
  (logior (ash sign (1- (sf-width fmt))) (ash (1+ (sf-emax fmt)) (1- (sf-prec fmt)))))

(defun sf-zero (fmt sign)
  "a zero result: the SPU's single precision has only +0"
  (if (= fmt +sf-spu+) 0 (ash sign (1- (sf-width fmt)))))

(defun sf-overflow (fmt sign rm)
  "the result of an overflow: SPU singles saturate, IEEE follows RM"
  (let ((maxv (logior (ash (sf-emax fmt) (1- (sf-prec fmt))) (ones (1- (sf-prec fmt))))))
    (cond ((= fmt +sf-spu+) (logior (ash sign 31) maxv))
          ((or (= rm +rm-near+)
               (and (= rm +rm-up+) (= sign 0))
               (and (= rm +rm-down+) (= sign 1)))
           (sf-inf fmt sign))
          (t (logior (ash sign (1- (sf-width fmt))) maxv)))))

(defun sf-round (fmt sign mant exp rm)
  "the FMT bits of (-1)^sign * mant * 2^exp rounded by RM (the SPU single
   format always truncates); MANT > 0, below 2^120"
  (let* ((p (sf-prec fmt))
         (n (integer-length mant))
         (e (+ exp n -1 (sf-bias fmt)))   ; biased exponent of the leading bit
         (shift (- n p)))
    (when (< e 1)
      (when (= fmt +sf-spu+)
        (return-from sf-round 0))         ; below the smallest normal: +0
      (setq shift (+ shift (- 1 e)) e 1)) ; IEEE: a denormal result
    (let* ((rm (if (= fmt +sf-spu+) +rm-zero+ rm))
           (q (ash mant (- shift)))
           (r (if (> shift 0) (logand mant (ones shift)) 0))
           (half (if (> shift 0) (ash 1 (1- shift)) 0))
           (inc (cond ((= r 0) 0)
                      ((= rm +rm-near+) (b2i (or (> r half) (and (= r half) (oddp q)))))
                      ((= rm +rm-up+) (- 1 sign))
                      ((= rm +rm-down+) sign)
                      (t 0)))
           ;; the exponent field and the mantissa add up: a carry out of
           ;; the mantissa (or out of a denormal) bumps the exponent
           (mag (+ (ash (1- e) (1- p)) q inc)))
      (if (> mag (logior (ash (sf-emax fmt) (1- p)) (ones (1- p))))
          (sf-overflow fmt sign rm)
          (logior (ash sign (1- (sf-width fmt))) mag)))))

(defun sf-add (fmt sa ma ea sb mb eb rm)
  "round((-1)^sa*ma*2^ea + (-1)^sb*mb*2^eb); mantissas below 2^110"
  (cond
    ((and (= ma 0) (= mb 0))
     (sf-zero fmt (if (= sa sb) sa (b2i (= rm +rm-down+)))))
    ((= ma 0) (sf-round fmt sb mb eb rm))
    ((= mb 0) (sf-round fmt sa ma ea rm))
    (t
     ;; same bit length, then |a| >= |b|
     (let ((la (integer-length ma)) (lb (integer-length mb)))
       (if (< la lb)
           (setq ma (ash ma (- lb la)) ea (- ea (- lb la)))
           (setq mb (ash mb (- la lb)) eb (- eb (- la lb)))))
     (when (or (< ea eb) (and (= ea eb) (< ma mb)))
       (rotatef sa sb) (rotatef ma mb) (rotatef ea eb))
     (let* ((w (integer-length ma))
            (d (- ea eb))
            (a (ash ma 3))
            ;; b aligned to a's exponent - 3; bits shifted out become sticky
            (b (cond ((<= d 3) (ash mb (- 3 d)))
                     ((>= (- d 3) w) 1)
                     (t (logior (ash mb (- 3 d))
                                (b2i (/= (logand mb (ones (- d 3))) 0))))))
            (s (if (= sa sb) (+ a b) (- a b))))
       (if (= s 0)
           (sf-zero fmt (b2i (= rm +rm-down+)))
           (sf-round fmt sa s (- ea 3) rm))))))

(defun sf-mul (fmt sa ma ea sb mb eb rm)
  (if (or (= ma 0) (= mb 0))
      (sf-zero fmt (logxor sa sb))
      (sf-round fmt (logxor sa sb) (* ma mb) (+ ea eb) rm)))

(defun sf-div (fmt sa ma ea sb mb eb rm)
  "a / b, b nonzero"
  (if (= ma 0)
      (sf-zero fmt (logxor sa sb))
      (let* ((k (+ (sf-prec fmt) 3 (integer-length mb)))
             (q (floor (ash ma k) mb))
             (sticky (b2i (/= (* q mb) (ash ma k)))))
        (sf-round fmt (logxor sa sb) (logior (ash q 1) sticky) (- ea eb k 1) rm))))

;;; ---- operations on bit patterns ---------------------------------------------

(defmacro with-sf ((fmt &rest vars) &body body)
  "bind S-x, M-x and E-x (sign, mantissa, exponent) of each bits variable x"
  `(let* ,(loop for v in vars
                for n = (symbol-name v)
                append `((,(intern (concatenate 'string "S-" n)) (sf-sign ,fmt ,v))
                         (,(intern (concatenate 'string "M-" n)) (sf-mant ,fmt ,v))
                         (,(intern (concatenate 'string "E-" n)) (sf-exp ,fmt ,v))))
     ,@body))

(defun sf-fadd (fmt a b rm)
  (with-sf (fmt a b) (sf-add fmt s-a m-a e-a s-b m-b e-b rm)))

(defun sf-fmul (fmt a b rm)
  (with-sf (fmt a b) (sf-mul fmt s-a m-a e-a s-b m-b e-b rm)))

(defun sf-ffma (fmt a b c rm)
  "a * b + c with one rounding"
  (with-sf (fmt a b c)
    (sf-add fmt (logxor s-a s-b) (* m-a m-b) (+ e-a e-b) s-c m-c e-c rm)))

(defun sf-neg (fmt x) (logxor x (ash 1 (1- (sf-width fmt)))))

(defun sf-key (fmt x)
  "a signed integer ordered as the value of X (zero and denormals 0)"
  (let ((mag (ldb (byte (1- (sf-width fmt)) 0) x)))
    (cond ((= (sf-bexp fmt x) 0) 0)
          ((= (sf-sign fmt x) 1) (- mag))
          (t mag))))

;;; ---- SPU single precision (32-bit lane values) --------------------------------

(defun spu-fa (a b) (sf-fadd +sf-spu+ a b +rm-zero+))
(defun spu-fs (a b) (sf-fadd +sf-spu+ a (sf-neg +sf-spu+ b) +rm-zero+))
(defun spu-fm (a b) (sf-fmul +sf-spu+ a b +rm-zero+))
(defun spu-fma (a b c) (sf-ffma +sf-spu+ a b c +rm-zero+))

(defun spu-frest (a)
  "reciprocal estimate. TODO: the hardware's table estimate; this is the
   truncated exact reciprocal (and FI passes it through)."
  (with-sf (+sf-spu+ a)
    (if (= m-a 0)
        (sf-overflow +sf-spu+ s-a +rm-zero+)
        (sf-div +sf-spu+ 0 1 0 s-a m-a e-a +rm-zero+))))

(defun spu-frsqest (a)
  "reciprocal square root estimate of |a|. TODO: the hardware's table."
  (with-sf (+sf-spu+ a)
    (if (= m-a 0)
        (sf-overflow +sf-spu+ 0 +rm-zero+)
        ;; sqrt(m * 2^e) with an even exponent and 60 bits of root
        (let* ((m (if (oddp e-a) (ash m-a 1) m-a))
               (e (if (oddp e-a) (1- e-a) e-a))
               (root (isqrt (ash m 96))))
          (sf-div +sf-spu+ 0 1 0 0 root (- (floor e 2) 48) +rm-zero+)))))

;;; ---- IEEE double (64-bit lane values) -------------------------------------------

(defun spu-dfa (a b rm)
  (let ((f +sf-ieee-d+))
    (cond ((or (sf-nan-p f a) (sf-nan-p f b)) +f64-default-nan+)
          ((and (sf-inf-p f a) (sf-inf-p f b))
           (if (= (sf-sign f a) (sf-sign f b)) a +f64-default-nan+))
          ((sf-inf-p f a) a)
          ((sf-inf-p f b) b)
          (t (sf-fadd f a b rm)))))

(defun spu-dfm (a b rm)
  (let ((f +sf-ieee-d+))
    (cond ((or (sf-nan-p f a) (sf-nan-p f b)) +f64-default-nan+)
          ((or (sf-inf-p f a) (sf-inf-p f b))
           ;; inf * 0 is invalid (an inf's mantissa is nonzero)
           (if (or (= (sf-mant f a) 0) (= (sf-mant f b) 0))
               +f64-default-nan+
               (sf-inf f (logxor (sf-sign f a) (sf-sign f b)))))
          (t (sf-fmul f a b rm)))))

(defun spu-dfma (a b c rm)
  "a * b + c, one rounding"
  (let ((f +sf-ieee-d+))
    (cond ((or (sf-nan-p f a) (sf-nan-p f b) (sf-nan-p f c)) +f64-default-nan+)
          ((or (sf-inf-p f a) (sf-inf-p f b))
           (let ((p (spu-dfm a b rm)))      ; inf or NaN
             (spu-dfa p c rm)))
          ((sf-inf-p f c) c)
          (t (sf-ffma f a b c rm)))))

(defun spu-dneg (x)
  "negate a result, NaN excepted"
  (if (sf-nan-p +sf-ieee-d+ x) x (sf-neg +sf-ieee-d+ x)))

(defun spu-dkey (x)
  "comparison key of a double; denormals compare as zero; not for NaNs"
  (let ((f +sf-ieee-d+))
    (if (sf-inf-p f x)
        (if (= (sf-sign f x) 1) (- (ldb (byte 63 0) x)) (ldb (byte 63 0) x))
        (sf-key f x))))
