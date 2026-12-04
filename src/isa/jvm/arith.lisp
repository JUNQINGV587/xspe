;;;; arith.lisp - the JVM's arithmetic, logic, shifts, conversions and comparisons of int, long, float and double.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS21] 6.5, each instruction's page, and [JLS21] for the rules they
;;;; cite. Integers are two's complement, and a result that does not fit is
;;;; its low 32 or 64 bits ("the result is the 32 low-order bits of the true
;;;; mathematical result", 6.5.iadd); the operands on the stack are bit
;;;; patterns, read signed with SEXT where the meaning is signed.
;;;;
;;;;   idiv ldiv  round toward zero ([JLS21] 15.17.2); the most negative
;;;;              value divided by -1 is itself ("overflow ... the result is
;;;;              equal to the dividend", 6.5.idiv); a zero divisor throws
;;;;              ArithmeticException (:divide-error, before any write)
;;;;   irem lrem  value1 - (value1 / value2) * value2: the sign of the
;;;;              dividend (CL's REM); by zero ArithmeticException
;;;;   shifts     by the low 5 bits of value2 for an int, the low 6 for a
;;;;              long (6.5.ishl, 6.5.lshl); ishr and lshr fill with the sign
;;;;
;;;; Floats are IEEE 754 binary32 and binary64 bit patterns computed with
;;;; the core primitives (docs/float.md) in round to nearest, ties to even
;;;; ([JVMS21] 2.8: "round to nearest" for every operation but the
;;;; conversions to an integer, which round toward zero), with gradual
;;;; underflow, no trap and no flag a program can read. A NaN result is the
;;;; primitive's (fdefault-nan): [JVMS21] 2.3.2 lets an implementation give
;;;; any NaN. The kit computes FP-strict in every model (model.lisp).
;;;;
;;;;   frem drem  NOT IEEE's remainder: "the result of frem is not the same
;;;;              as that of the so-called remainder operation defined by
;;;;              IEEE 754 ... the result has the sign of the dividend"
;;;;              (6.5.frem; [JLS21] 15.17.3 "analogous to that of the C
;;;;              library function fmod"). Written as a rule around FREM:
;;;;              IEEE's r = a - n b, n the nearest integer to a / b, has
;;;;              |r| <= |b| / 2. When r is 0, a NaN, or has a's sign, it
;;;;              is the truncated remainder. Otherwise the truncated one is
;;;;              r + copysign(|b|, a): their signs differ and |r| <= |b| / 2,
;;;;              so the sum lies in [|b| / 2, |b|), is that remainder, and
;;;;              is exact (the remainder of two floats is representable), so
;;;;              FADD gives it unrounded
;;;;   fcmpl fcmpg  1, 0 or -1; a NaN operand gives -1 for fcmpl and 1 for
;;;;              fcmpg; +0 and -0 are equal (6.5.fcmp<op>)
;;;;   f2i f2l d2i d2l  round toward zero, a NaN to 0, a value out of range to
;;;;              the int's or long's limit of its sign (6.5.f2i): FCVT-TO-INT
;;;;              with the limits, which gives 0 for a NaN
;;;;   i2b i2c i2s  the low 8, 16 bits, sign- or zero-extended (6.5.i2b)

(in-package :isa.jvm)

;; Java's floating-point remainder (the header)
(defmacro java-frem (fmt a b)
  (let ((r (gensym "R")) (ga (gensym "A")) (gb (gensym "B")))
    `(let* ((,ga ,a) (,gb ,b) (,r (frem ,fmt ,ga ,gb)))
       (if (or (fnan-p ,fmt ,r) (fzero-p ,fmt ,r) (= (fsign ,fmt ,r) (fsign ,fmt ,ga)))
           ,r
           (fadd ,fmt :rne ,r (fcopysign ,fmt ,gb ,ga))))))

;; fcmpl/fcmpg, dcmpl/dcmpg: NAN is the result when an operand is a NaN
(defmacro java-fcmp (fmt a b nan)
  `(cond ((= (funord ,fmt ,a ,b) 1) ,nan)
         ((= (flt ,fmt ,b ,a) 1) 1)
         ((= (feq ,fmt ,a ,b) 1) 0)
         (t #xFFFFFFFF)))

;;; int
(defjvm iadd (a b) (wrap 32 (+ a b)))
(defjvm isub (a b) (wrap 32 (- a b)))
(defjvm imul (a b) (wrap 32 (* a b)))
(defjvm idiv (a b) (:trap ((= b 0) :divide-error)) (wrap 32 (truncate (sext 32 a) (sext 32 b))))
(defjvm irem (a b) (:trap ((= b 0) :divide-error)) (wrap 32 (rem (sext 32 a) (sext 32 b))))
(defjvm ineg (a) (wrap 32 (- a)))
(defjvm ishl (a b) (wrap 32 (ash a (logand b 31))))
(defjvm ishr (a b) (wrap 32 (ash (sext 32 a) (- (logand b 31)))))
(defjvm iushr (a b) (ash a (- (logand b 31))))
(defjvm iand (a b) (logand a b))
(defjvm ior (a b) (logior a b))
(defjvm ixor (a b) (logxor a b))

;;; long
(defjvm ladd (a b) (wrap 64 (+ a b)))
(defjvm lsub (a b) (wrap 64 (- a b)))
(defjvm lmul (a b) (wrap 64 (* a b)))
(defjvm ldiv (a b) (:trap ((= b 0) :divide-error)) (wrap 64 (truncate (sext 64 a) (sext 64 b))))
(defjvm lrem (a b) (:trap ((= b 0) :divide-error)) (wrap 64 (rem (sext 64 a) (sext 64 b))))
(defjvm lneg (a) (wrap 64 (- a)))
(defjvm lshl (a b) (wrap 64 (ash a (logand b 63))))
(defjvm lshr (a b) (wrap 64 (ash (sext 64 a) (- (logand b 63)))))
(defjvm lushr (a b) (ash a (- (logand b 63))))
(defjvm land (a b) (logand a b))
(defjvm lor (a b) (logior a b))
(defjvm lxor (a b) (logxor a b))
;; 6.5.lcmp: 1, 0 or -1, signed
(defjvm lcmp (a b)
  (let ((x (sext 64 a)) (y (sext 64 b)))
    (cond ((> x y) 1) ((= x y) 0) (t #xFFFFFFFF))))

;;; float
(defjvm fadd (a b) (fadd :f32 :rne a b))
(defjvm fsub (a b) (fsub :f32 :rne a b))
(defjvm fmul (a b) (fmul :f32 :rne a b))
(defjvm fdiv (a b) (fdiv :f32 :rne a b))
(defjvm frem (a b) (java-frem :f32 a b))
(defjvm fneg (a) (fneg :f32 a))
(defjvm fcmpl (a b) (java-fcmp :f32 a b #xFFFFFFFF))
(defjvm fcmpg (a b) (java-fcmp :f32 a b 1))

;;; double
(defjvm dadd (a b) (fadd :f64 :rne a b))
(defjvm dsub (a b) (fsub :f64 :rne a b))
(defjvm dmul (a b) (fmul :f64 :rne a b))
(defjvm ddiv (a b) (fdiv :f64 :rne a b))
(defjvm drem (a b) (java-frem :f64 a b))
(defjvm dneg (a) (fneg :f64 a))
(defjvm dcmpl (a b) (java-fcmp :f64 a b #xFFFFFFFF))
(defjvm dcmpg (a b) (java-fcmp :f64 a b 1))

;;; conversions [JVMS21] 2.11.4, 6.5
(defjvm i2l (a) (wrap 64 (sext 32 a)))
(defjvm i2f (a) (int-to-f :f32 :rne (sext 32 a)))
(defjvm i2d (a) (int-to-f :f64 :rne (sext 32 a)))
(defjvm l2i (a) (wrap 32 a))
(defjvm l2f (a) (int-to-f :f32 :rne (sext 64 a)))
(defjvm l2d (a) (int-to-f :f64 :rne (sext 64 a)))
(defjvm f2i (a) (wrap 32 (fcvt-to-int :f32 :rtz a -2147483648 2147483647)))
(defjvm f2l (a) (wrap 64 (fcvt-to-int :f32 :rtz a -9223372036854775808 9223372036854775807)))
(defjvm f2d (a) (fcvt :f64 :f32 :rne a))
(defjvm d2i (a) (wrap 32 (fcvt-to-int :f64 :rtz a -2147483648 2147483647)))
(defjvm d2l (a) (wrap 64 (fcvt-to-int :f64 :rtz a -9223372036854775808 9223372036854775807)))
(defjvm d2f (a) (fcvt :f32 :f64 :rne a))
(defjvm i2b (a) (wrap 32 (sext 8 a)))
(defjvm i2c (a) (wrap 16 a))
(defjvm i2s (a) (wrap 32 (sext 16 a)))
