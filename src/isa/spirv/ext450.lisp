;;;; ext450.lisp - semantics of the GLSL.std.450 extended instructions used for selection.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Named (glsl Name). Quotes are from the GLSL.std.450 specification
;;;; (version 1.00 revision 2); precisions from Vulkan's "Precision and
;;;; Operation of SPIR-V Instructions". The Find* instructions are "limited
;;;; to 32-bit width components".

;; the float of the integer I, a zero taking the sign of X (trunc(-0.5) is -0)

(in-package :isa.spirv)

(defmacro spv-fint (w x i)
  (let ((r (gensym "R")))
    `(let ((,r (,(if (= w 32) 'f32-bits 'f64-bits) (float ,i ,(spv-float-proto w)))))
       (if (spv-fzero ,w ,r) (logior ,r (logand ,x ,(ash 1 (1- w)))) ,r))))

;;; ---- integers

(defspv (glsl SAbs) (x)
  "|x| as a signed integer; the most negative value is its own absolute value."
  (:int (w) (wrap w (abs (sext w x)))))

(defspv (glsl SSign) (x) (:int (w) (wrap w (signum (sext w x)))))
(defspv (glsl UMin) (x y) (:int (w) (if (< y x) y x)))
(defspv (glsl UMax) (x y) (:int (w) (if (< x y) y x)))
(defspv (glsl SMin) (x y) (:int (w) (if (< (sext w y) (sext w x)) y x)))
(defspv (glsl SMax) (x y) (:int (w) (if (< (sext w x) (sext w y)) y x)))

(defspv (glsl UClamp) (x minval maxval)
  "min(max(x, minVal), maxVal); undefined if minVal > maxVal."
  (:int (w) (if (> minval maxval)
                (spv-undef w)
                (if (< maxval x) maxval (if (< x minval) minval x)))))

(defspv (glsl SClamp) (x minval maxval)
  "min(max(x, minVal), maxVal), signed; undefined if minVal > maxVal."
  (:int (w) (if (> (sext w minval) (sext w maxval))
                (spv-undef w)
                (if (< (sext w maxval) (sext w x)) maxval (if (< (sext w x) (sext w minval)) minval x)))))

(defspv (glsl FindILsb) (value)
  "The bit number of the least-significant 1 bit; -1 for 0."
  (:int (w) :require (= w 32) (if (= value 0) (ones w) (ctz w value))))

(defspv (glsl FindUMsb) (value)
  "The bit number of the most-significant 1 bit; -1 for 0."
  (:int (w) :require (= w 32) (if (= value 0) (ones w) (- (1- w) (clz w value)))))

(defspv (glsl FindSMsb) (value)
  "For a positive value the most-significant 1 bit, for a negative one the
   most-significant 0 bit; -1 for 0 and -1."
  (:int (w) :require (= w 32)
    (let ((v (if (logbitp (1- w) value) (wrap w (lognot value)) value)))
      (if (= v 0) (ones w) (- (1- w) (clz w v))))))

;;; ---- floats

(defspv (glsl FAbs) (x)
  "Clears the sign bit. Exact."
  (:float (w) (fop w (x) (logand x (ones (1- w))) :bits t)))

(defspv (glsl FMin) (x y)
  "y if y < x, else x. Exact. Undefined if either operand is a NaN."
  (:float (w) (fop w (x y) (if (< y x) y x) :guard ((or (spv-fnan w x) (spv-fnan w y)) (spv-undef w)))))

(defspv (glsl FMax) (x y)
  "y if x < y, else x. Exact. Undefined if either operand is a NaN."
  (:float (w) (fop w (x y) (if (< x y) y x) :guard ((or (spv-fnan w x) (spv-fnan w y)) (spv-undef w)))))

(defspv (glsl FClamp) (x minval maxval)
  "min(max(x, minVal), maxVal); undefined if minVal > maxVal (or a NaN)."
  (:float (w)
    (fop w (x minval maxval)
         (if (< maxval x) maxval (if (< x minval) minval x))
         :guard ((or (spv-fnan w x) (spv-fnan w minval) (spv-fnan w maxval)
                     (> (fval w minval) (fval w maxval)))
                 (spv-undef w)))))

(defspv (glsl Fma) (a b c)
  "a * b + c. Vulkan: the precision is inherited from OpFMul then OpFAdd,
   so a fused and an unfused result are both allowed."
  (:float (w) (fop w (a b c) (+ (* a b) c) :inexact t)))

(defspv (glsl FMix) (x y a)
  "x * (1 - a) + y * a. Precision inherited."
  (:float (w) (fop w (x y a) (+ (* x (- 1 a)) (* y a)) :inexact t)))

(defspv (glsl Sqrt) (x)
  "Precision inherited from 1.0 / InverseSqrt. A negative x makes a NaN."
  (:float (w) (fop w (x) (sqrt x) :inexact t
                   :guard ((and (logbitp (1- w) x) (not (spv-fzero w x)))
                           (fnonfinite w (spv-fqnan w))))))

(defspv (glsl InverseSqrt) (x)
  "Within 2 ULP. A zero makes an infinity, a negative x a NaN."
  (:float (w) (fop w (x) (/ 1 (sqrt x)) :ulp 20
                   :guard ((or (spv-fzero w x) (logbitp (1- w) x))
                           (fnonfinite w (if (spv-fzero w x)
                                            (logior (logand x (ash 1 (1- w))) (spv-finf w))
                                            (spv-fqnan w)))))))

(defspv (glsl Trunc) (x)
  "The nearest whole number toward 0. Exact."
  (:float (w) (fop w (x) (spv-fint w x (truncate (fval w x))) :bits t :guard ((spv-fspecial w x) x))))

(defspv (glsl Floor) (x)
  (:float (w) (fop w (x) (spv-fint w x (floor (fval w x))) :bits t :guard ((spv-fspecial w x) x))))

(defspv (glsl Ceil) (x)
  (:float (w) (fop w (x) (spv-fint w x (ceiling (fval w x))) :bits t :guard ((spv-fspecial w x) x))))

(defspv (glsl RoundEven) (x)
  "The nearest whole number, a fraction of 0.5 to the even one. Exact."
  (:float (w) (fop w (x) (spv-fint w x (round (fval w x))) :bits t :guard ((spv-fspecial w x) x))))

(defspv (glsl Round) (x)
  "The nearest whole number; 'a fractional part of 0.5 will round in a
   direction chosen by the implementation': to even or away from 0."
  (:float (w)
    (fop w (x)
         (let* ((f (fval w x)) (q (truncate f)))
           (spv-either (spv-fint w x (round f))
                       (spv-fint w x (if (>= (abs (- f q)) 0.5) (+ q (if (minusp f) -1 1)) q))))
         :bits t :guard ((spv-fspecial w x) x))))

;;; ---- transcendental functions [GLSL450]: Vulkan bounds them by absolute or relative
;;; error ([VKSPEC], "Precision and Operation of SPIR-V Instructions"), written as
;;; inherited precision around the exact function

(defspv (glsl Exp2) (x)
  "2^x. Vulkan: within 3 + 2|x| ULP."
  (:float (w) (fop w (x) (expt 2 x) :inexact t)))

(defspv (glsl Log2) (x)
  "log2(x); a negative x makes a NaN. Vulkan: absolute error 2^-21 in
   [0.5, 2.0], else 3 ULP."
  (:float (w) (fop w (x) (log x 2) :inexact t)))

(defspv (glsl Sin) (x)
  "sin(x). Vulkan: absolute error 2^-11 in [-pi, pi]."
  (:float (w) (fop w (x) (sin x) :inexact t)))

(defspv (glsl Cos) (x)
  "cos(x). Vulkan: absolute error 2^-11 in [-pi, pi]."
  (:float (w) (fop w (x) (cos x) :inexact t)))

(defspv (glsl Pow) (x y)
  "x^y; undefined for x < 0, or x = 0 and y <= 0. Vulkan: inherited from exp2(y * log2(x))."
  (:float (w) (fop w (x y) (expt x y) :inexact t
                   :guard ((or (and (logbitp (1- w) x) (not (spv-fzero w x)))
                               (and (spv-fzero w x) (or (spv-fzero w y) (logbitp (1- w) y))))
                           (spv-undef w)))))
