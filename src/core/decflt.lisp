;;;; decflt.lisp - DEC's floating formats F, D, G and H: their layout, zeros, reserved operand, range and rounding, and exact arithmetic on them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The kit describes the formats once; each ISA that has them (the VAX,
;;;; src/isa/vax/fpu.lisp; the PDP-11's FP11, F and D; the Alpha's VAX
;;;; formats) states only its own rules with it: what a reserved operand
;;;; or a range error does (a fault, a trap, a true zero), which rounding
;;;; an instruction uses. [VAXARM] "Data Types" *(unverified: from memory)*:
;;;;
;;;;   format  bytes  exponent  bias   fraction  precision
;;;;   :dec-f   4      8 bits    128    23 bits   24
;;;;   :dec-d   8      8 bits    128    55 bits   56
;;;;   :dec-g   8     11 bits   1024    52 bits   53
;;;;   :dec-h  16     15 bits  16384   112 bits  113
;;;;
;;;; A value is (-1)^s * 0.1f * 2^(e - bias), the leading 1 hidden. The
;;;; layout is 16-bit words, each little-endian, the most significant word
;;;; at the lowest address: the first word holds s (bit 15), e, and the
;;;; leading bits of f. DEC-CANON reverses the words, so that s, e and f
;;;; lie from the top of the value down as in an IEEE layout. Every macro
;;;; here takes and gives values in the memory layout.
;;;;
;;;; There are no infinities, NaNs or denormals. e = 0 with s = 0 is zero
;;;; whatever f holds (a "dirty zero"); e = 0 with s = 1 is the reserved
;;;; operand (DEC-RESERVED-P). A result the kit makes is a true zero, all
;;;; bits 0, or a normal value.
;;;;
;;;; Rounding (DEC-RESULT): :round adds 1 at the bit below the last bit of
;;;; the precision and truncates (to nearest, ties away from zero, since
;;;; the kit rounds the exact value); :chop truncates. The exponent range
;;;; is checked after the rounding: a status of +dec-overflow+ or
;;;; +dec-underflow+, for the ISA to act on.
;;;;
;;;; The arithmetic (WITH-DEC-ARITH) is exact on integers before the one
;;;; rounding: an addition aligns to three bits below the larger operand's
;;;; last (guard, round, sticky), which rounds as the exact sum does; a
;;;; product keeps three bits more than the precision and a sticky bit, in
;;;; 64-bit limbs (H's 113-bit significands make a 226-bit product); a
;;;; quotient is a long division to two bits past the precision and a
;;;; sticky bit. Every significand fits 128 bits. The ISA checks reserved
;;;; operands and a zero divisor first.

(in-package :core)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *dec-float-formats*
    '((:dec-f 4 8 23 128) (:dec-d 8 8 55 128) (:dec-g 8 11 52 1024) (:dec-h 16 15 112 16384))
    "(format bytes exponent-bits fraction-bits bias)")
  (defun dec-format (fmt)
    (or (assoc fmt *dec-float-formats*) (error "~S is not a DEC floating format" fmt)))
  (defun dec-bits (fmt) (* 8 (second (dec-format fmt))))
  (defun dec-we (fmt) (third (dec-format fmt)))
  (defun dec-wf (fmt) (fourth (dec-format fmt)))
  (defun dec-bias (fmt) (fifth (dec-format fmt)))
  (defun dec-precision (fmt) (1+ (dec-wf fmt)))
  (defun dec-emax (fmt) (1- (ash 1 (dec-we fmt)))))

(defconstant +dec-ok+ 0)
(defconstant +dec-overflow+ 1)
(defconstant +dec-underflow+ 2)

;;; ---- the layout ----------------------------------------------------------------------

(defmacro dec-canon (fmt x)
  "X with its 16-bit words reversed (an involution: back to the memory layout too)"
  (let ((nw (/ (dec-bits fmt) 16)) (v (gensym "X")))
    `(let ((,v ,x))
       (logior ,@(loop for i below nw collect `(ash (bit-field ,v ,(* 16 i) 16) ,(* 16 (- nw 1 i))))))))

(defmacro dec-sign (fmt x) (dec-format fmt) `(bit-at ,x 15))
(defmacro dec-exp (fmt x) "the biased exponent" `(bit-field ,x ,(- 15 (dec-we fmt)) ,(dec-we fmt)))
(defmacro dec-frac (fmt x) `(bit-field (dec-canon ,fmt ,x) 0 ,(dec-wf fmt)))
(defmacro dec-zero-p (fmt x) "a zero, true or dirty" `(and (= (dec-sign ,fmt ,x) 0) (= (dec-exp ,fmt ,x) 0)))
(defmacro dec-reserved-p (fmt x) `(and (= (dec-sign ,fmt ,x) 1) (= (dec-exp ,fmt ,x) 0)))

(defmacro dec-sig (fmt x)
  "the significand with its hidden bit, an integer of the precision's bits; 0 for a zero"
  (let ((v (gensym "X")))
    `(let ((,v ,x))
       (if (= (dec-exp ,fmt ,v) 0) 0 (logior ,(ash 1 (dec-wf fmt)) (dec-frac ,fmt ,v))))))

(defmacro dec-uexp (fmt x)
  "the exponent of the significand's unit: the value is (dec-sig) * 2^(dec-uexp)"
  `(- (dec-exp ,fmt ,x) ,(+ (dec-bias fmt) (dec-precision fmt))))

(defmacro dec-pack (fmt s e f)
  "the value of sign S, biased exponent E (1 to the maximum) and fraction F"
  `(dec-canon ,fmt (logior (ash ,s ,(1- (dec-bits fmt))) (ash (wrap ,(dec-we fmt) ,e) ,(dec-wf fmt)) ,f)))

(defmacro dec-negate (fmt x)
  "-X (X neither a zero nor reserved)"
  (dec-format fmt)
  `(logxor ,x #x8000))

(defmacro dec-mag (fmt x)
  "an integer ordered as X's magnitude (X not reserved; a dirty zero below every normal value)"
  `(bit-field (dec-canon ,fmt ,x) 0 ,(1- (dec-bits fmt))))

(defmacro dec-key (fmt x)
  "a signed integer ordered as the values (X not reserved; every zero is 0)"
  (let ((v (gensym "X")))
    `(let ((,v ,x))
       (if (= (dec-exp ,fmt ,v) 0)
           0
           (if (= (dec-sign ,fmt ,v) 1) (- (dec-mag ,fmt ,v)) (dec-mag ,fmt ,v))))))

;;; ---- rounding ------------------------------------------------------------------------

(defun dec-round-sig (p sig mode)
  "SIG (> 0) rounded to P bits (MODE 0 :round, 1 :chop) and normalized:
   an integer of P bits"
  (declare (type (unsigned-byte 8) p) (type (unsigned-byte 128) sig) (type (unsigned-byte 1) mode))
  (let ((l (integer-length sig)))
    (if (<= l p)
        (wrap 128 (ash sig (- p l)))
        (let* ((sh (- l p))
               (m (+ (ash sig (- sh)) (if (and (= mode 0) (= (bit-at sig (- sh 1)) 1)) 1 0))))
          (if (= m (ash 1 p)) (ash m -1) m)))))

(defun dec-round-shift (p sig mode)
  "the exponent DEC-ROUND-SIG's result has over SIG's: SIG * 2^e is about
   (dec-round-sig p sig mode) * 2^(e + this)"
  (declare (type (unsigned-byte 8) p) (type (unsigned-byte 128) sig) (type (unsigned-byte 1) mode))
  (let ((l (integer-length sig)))
    (if (<= l p)
        (- l p)
        (let* ((sh (- l p))
               (m (+ (ash sig (- sh)) (if (and (= mode 0) (= (bit-at sig (- sh 1)) 1)) 1 0))))
          (if (= m (ash 1 p)) (+ sh 1) sh)))))

(defmacro dec-result (((r status) fmt s e sig &key (rounding :round)) &body body)
  "BODY with R the value (-1)^S * SIG * 2^E of FMT, rounded (:round or :chop),
   and STATUS +dec-ok+, +dec-overflow+ or +dec-underflow+ (R 0 then). SIG 0
   is a true zero."
  (let ((g (gensym "SIG")) (be (gensym "E")) (mode (ecase rounding (:round 0) (:chop 1)))
        (p (dec-precision fmt)))
    `(let* ((,g ,sig)
            (,be (if (= ,g 0) 0 (+ ,e (dec-round-shift ,p ,g ,mode) ,(+ p (dec-bias fmt)))))
            (,status (cond ((= ,g 0) +dec-ok+)
                           ((> ,be ,(dec-emax fmt)) +dec-overflow+)
                           ((< ,be 1) +dec-underflow+)
                           (t +dec-ok+)))
            (,r (if (or (= ,g 0) (/= ,status +dec-ok+))
                    0
                    (dec-pack ,fmt ,s ,be (wrap ,(dec-wf fmt) (dec-round-sig ,p ,g ,mode))))))
       ,@body)))

;;; ---- exact significand operations ----------------------------------------------------

(defun dec-shr-sticky (m k)
  "M shifted right K bits, the bits shifted out ORed into bit 0"
  (declare (type (unsigned-byte 128) m) (type (unsigned-byte 32) k))
  (if (>= k 128)
      (b2i (/= m 0))
      (logior (ash m (- k)) (b2i (/= (bit-field m 0 k) 0)))))

(defun dec-mul-shr (a b k)
  "A * B (each below 2^113) shifted right K bits (1-127), the bits shifted
   out ORed into bit 0; the result below 2^128"
  (declare (type (unsigned-byte 113) a b) (type (unsigned-byte 7) k))
  (let* ((a0 (wrap 64 a)) (a1 (ash a -64)) (b0 (wrap 64 b)) (b1 (ash b -64))
         (lo (* a0 b0))
         (mid (+ (* a0 b1) (* a1 b0)))
         (c (+ (ash lo -64) (wrap 64 mid)))
         (low (logior (ash (wrap 64 c) 64) (wrap 64 lo)))
         (high (+ (* a1 b1) (ash mid -64) (ash c -64))))
    (wrap 128 (logior (ash high (- 128 k)) (ash low (- k)) (b2i (/= (bit-field low 0 k) 0))))))

(defun dec-mul-floor (a b k)
  "A * B (each below 2^128) shifted right K bits (0-255) and truncated, the
   result below 2^128: an exact product in four 64-bit limbs, for what an
   ISA truncates at its own width (the VAX's EMOD and POLY)"
  (declare (type (unsigned-byte 128) a b) (type (unsigned-byte 8) k))
  (let* ((a0 (wrap 64 a)) (a1 (ash a -64)) (b0 (wrap 64 b)) (b1 (ash b -64))
         (p00 (* a0 b0)) (p01 (* a0 b1)) (p10 (* a1 b0)) (p11 (* a1 b1))
         (c1 (+ (ash p00 -64) (wrap 64 p01) (wrap 64 p10)))
         (c2 (+ (ash c1 -64) (ash p01 -64) (ash p10 -64) (wrap 64 p11)))
         (c3 (+ (ash c2 -64) (ash p11 -64)))
         (lo (logior (ash (wrap 64 c1) 64) (wrap 64 p00)))
         (hi (wrap 128 (logior (ash (wrap 64 c3) 64) (wrap 64 c2)))))
    (cond ((= k 0) lo)
          ((>= k 128) (ash hi (- 128 k)))
          (t (wrap 128 (logior (ash hi (- 128 k)) (ash lo (- k))))))))

(defun dec-div-shl (a b n)
  "A * 2^N / B (B > 0, A < 2B) truncated, the remainder's being nonzero ORed
   into bit 0"
  (declare (type (unsigned-byte 113) a b) (type (unsigned-byte 8) n))
  (let ((q (if (>= a b) 1 0)) (r (if (>= a b) (- a b) a)))
    (declare (type (unsigned-byte 128) q) (type (unsigned-byte 114) r))
    (dotimes (i n)
      (setq r (* 2 r) q (wrap 128 (* 2 q)))
      (when (>= r b) (setq r (- r b) q (+ q 1))))
    (logior q (b2i (/= r 0)))))

(defmacro with-dec-arith (((r status) fmt op x y &key (rounding :round)) &body body)
  "BODY with R and STATUS (as DEC-RESULT's) of X OP Y in FMT, OP :add, :sub,
   :mul or :div, computed exactly and rounded once. X and Y are not reserved;
   for :div Y is not a zero."
  (let ((p (dec-precision fmt)) (a (gensym "A")) (b (gensym "B")))
    `(let* ((,a ,x) (,b ,y))
       ,(ecase op
          ((:add :sub)
           `(let* ((%sb (logxor (dec-sign ,fmt ,b) ,(if (eq op :sub) 1 0)))
                   (%big (>= (dec-mag ,fmt ,a) (dec-mag ,fmt ,b)))
                   (%s1 (if %big (dec-sign ,fmt ,a) %sb)) (%s2 (if %big %sb (dec-sign ,fmt ,a)))
                   (%m1 (if %big (dec-sig ,fmt ,a) (dec-sig ,fmt ,b)))
                   (%m2 (if %big (dec-sig ,fmt ,b) (dec-sig ,fmt ,a)))
                   (%e1 (if %big (dec-uexp ,fmt ,a) (dec-uexp ,fmt ,b)))
                   (%e2 (if %big (dec-uexp ,fmt ,b) (dec-uexp ,fmt ,a)))
                   (%k (if (= %m2 0) 0 (- %e1 %e2)))
                   (%big3 (ash %m1 3))
                   (%small3 (dec-shr-sticky (ash %m2 3) %k))
                   (%sum (if (= %s1 %s2) (+ %big3 %small3) (- %big3 %small3))))
              (dec-result ((,r ,status) ,fmt %s1 (- %e1 3) %sum :rounding ,rounding) ,@body)))
          (:mul
           `(let ((%s (logxor (dec-sign ,fmt ,a) (dec-sign ,fmt ,b)))
                  (%ma (dec-sig ,fmt ,a)) (%mb (dec-sig ,fmt ,b)))
              (dec-result ((,r ,status) ,fmt %s (+ (dec-uexp ,fmt ,a) (dec-uexp ,fmt ,b) ,(- p 3))
                           (if (or (= %ma 0) (= %mb 0)) 0 (dec-mul-shr %ma %mb ,(- p 3)))
                           :rounding ,rounding)
                ,@body)))
          (:div
           `(let ((%s (logxor (dec-sign ,fmt ,a) (dec-sign ,fmt ,b)))
                  (%ma (dec-sig ,fmt ,a)) (%mb (dec-sig ,fmt ,b)))
              (dec-result ((,r ,status) ,fmt %s (- (dec-uexp ,fmt ,a) (dec-uexp ,fmt ,b) ,(+ p 2))
                           (if (= %ma 0) 0 (dec-div-shl %ma %mb ,(+ p 2)))
                           :rounding ,rounding)
                ,@body)))))))

(defmacro with-dec-convert (((r status) to from x &key (rounding :round)) &body body)
  "BODY with R and STATUS (as DEC-RESULT's) of X, a FROM value (not
   reserved), in format TO"
  (let ((v (gensym "X")))
    `(let ((,v ,x))
       (dec-result ((,r ,status) ,to (dec-sign ,from ,v) (dec-uexp ,from ,v) (dec-sig ,from ,v)
                    :rounding ,rounding)
         ,@body))))
