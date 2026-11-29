;;;; flt.lisp - semantics of SPIR-V's floating-point arithmetic, comparisons, conversions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What SPIR-V under Vulkan guarantees (Vulkan 1.3, "Precision and
;;;; Operation of SPIR-V Instructions"), and how it is written here:
;;;;
;;;; * Rounding is to nearest even; it cannot be set (RoundingModeRTZ is a
;;;;   TODO). OpFAdd, OpFSub, OpFMul, conversions, comparisons and the sign
;;;;   operations are exact: correctly rounded IEEE 754 results.
;;;; * OpFDiv is within 2.5 ULP (for |divisor| in [2^-126, 2^126] for
;;;;   single precision); x / 0 for x /= 0 is the signed infinity. Written
;;;;   (spv-ulp w 25 exact).
;;;; * Inherited precisions (OpFRem, OpFMod, Fma, Sqrt ...) are written
;;;;   (spv-inexact w exact-value).
;;;; * Denormals: any denormal input or result may be flushed to zero, unless
;;;;   the DenormPreserve or DenormFlushToZero execution mode is declared
;;;;   (float controls). (FENV :denorm :any / :preserve / :flush)
;;;; * By default an implementation may assume operands and results are not
;;;;   NaN or infinite and may ignore the sign of zero, unless the
;;;;   SignedZeroInfNanPreserve execution mode is declared. An operation on or
;;;;   producing an infinity or NaN is then an undefined value. (FENV :nan
;;;;   :fast / :preserve)
;;;;
;;;; The FOP template (sem.lisp) applies that environment, so a body states
;;;; only the IEEE operation. Under (:denorm :preserve :nan :preserve) OpFAdd
;;;; on f32 instantiates to (f32-bits (+ (bits-f32 a) (bits-f32 b))).
;;;;
;;;; f16 (Float16) components are a TODO: they need an f16 <-> f32 rounding
;;;; helper, as Common Lisp has no half floats.

;; +infinity and the default quiet NaN of the W-bit format

(in-package :lps3.spirv)

(defmacro spv-finf (w)
  (multiple-value-bind (e f) (spv-float-format w) (ash (1- (ash 1 e)) f)))
(defmacro spv-fqnan (w)
  (multiple-value-bind (e f) (spv-float-format w) (logior (ash (1- (ash 1 e)) f) (ash 1 (1- f)))))

;; the IEEE result of a / b for a zero b: NaN for a zero or NaN a, else the
;; infinity of the sign a xor b. NaNs are the default quiet NaN.
(defmacro spv-fdiv-zero (w a b)
  (multiple-value-bind (e f) (spv-float-format w)
    `(if (or (spv-fzero ,w ,a) (spv-fnan ,w ,a))
         ,(logior (ash (1- (ash 1 e)) f) (ash 1 (1- f)))
         (logior (logand (logxor ,a ,b) ,(ash 1 (1- w))) ,(ash (1- (ash 1 e)) f)))))

;;; ---- arithmetic

(defspv OpFAdd (a b) "Correctly rounded." (:float (w) (fop w (a b) (+ a b))))
(defspv OpFSub (a b) "Correctly rounded." (:float (w) (fop w (a b) (- a b))))
(defspv OpFMul (a b) "Correctly rounded." (:float (w) (fop w (a b) (* a b))))

(defspv OpFDiv (a b)
  "Within 2.5 ULP. A non-zero over a zero is the signed infinity."
  (:float (w) (fop w (a b) (/ a b) :ulp 25
                   :guard ((spv-fzero w b) (fnonfinite w (spv-fdiv-zero w a b))))))

(defspv OpFRem (a b)
  "a - b * trunc(a / b), Vulkan's definition (precision inherited from
   those operations): the sign of a non-0 result comes from Operand 1. The
   result is undefined if Operand 2 is 0."
  (:float (w)
    (fop w (a b)
         (let ((q (fbits w (/ (fval w a) (fval w b)))))
           (if (spv-fspecial w q)
               (fnonfinite w (spv-fqnan w))
               (fbits w (- (fval w a) (* (fval w b) (ffloat w (truncate (fval w q))))))))
         :bits t :inexact t :guard ((spv-fzero w b) (spv-undef w)))))

(defspv OpFMod (a b)
  "a - b * floor(a / b): the sign of a non-0 result comes from Operand 2.
   Precision inherited. The result is undefined if Operand 2 is 0."
  (:float (w)
    (fop w (a b)
         (let ((q (fbits w (/ (fval w a) (fval w b)))))
           (if (spv-fspecial w q)
               (fnonfinite w (spv-fqnan w))
               (fbits w (- (fval w a) (* (fval w b) (ffloat w (floor (fval w q))))))))
         :bits t :inexact t :guard ((spv-fzero w b) (spv-undef w)))))

(defspv OpFNegate (a)
  "Inverts the sign bit (still a float operation: denormals, NaNs)."
  (:float (w) (fop w (a) (logxor a (ash 1 (1- w))) :bits t)))

;;; ---- comparisons: ordered ones are false, unordered ones true, when an
;;; operand is a NaN (meaningful only under :nan :preserve). -0 = +0.

(defspv OpFOrdEqual (a b)
  (:float (w) (fop w (a b) (and (not (spv-fnan w a)) (not (spv-fnan w b)) (= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFUnordEqual (a b)
  (:float (w) (fop w (a b) (or (spv-fnan w a) (spv-fnan w b) (= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFOrdNotEqual (a b)
  (:float (w) (fop w (a b) (and (not (spv-fnan w a)) (not (spv-fnan w b)) (/= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFUnordNotEqual (a b)
  (:float (w) (fop w (a b) (or (spv-fnan w a) (spv-fnan w b) (/= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFOrdLessThan (a b)
  (:float (w) (fop w (a b) (and (not (spv-fnan w a)) (not (spv-fnan w b)) (< (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFUnordLessThan (a b)
  (:float (w) (fop w (a b) (or (spv-fnan w a) (spv-fnan w b) (< (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFOrdGreaterThan (a b)
  (:float (w) (fop w (a b) (and (not (spv-fnan w a)) (not (spv-fnan w b)) (> (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFUnordGreaterThan (a b)
  (:float (w) (fop w (a b) (or (spv-fnan w a) (spv-fnan w b) (> (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFOrdLessThanEqual (a b)
  (:float (w) (fop w (a b) (and (not (spv-fnan w a)) (not (spv-fnan w b)) (<= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFUnordLessThanEqual (a b)
  (:float (w) (fop w (a b) (or (spv-fnan w a) (spv-fnan w b) (<= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFOrdGreaterThanEqual (a b)
  (:float (w) (fop w (a b) (and (not (spv-fnan w a)) (not (spv-fnan w b)) (>= (fval w a) (fval w b)))
                   :bits t :result :bool)))
(defspv OpFUnordGreaterThanEqual (a b)
  (:float (w) (fop w (a b) (or (spv-fnan w a) (spv-fnan w b) (>= (fval w a) (fval w b)))
                   :bits t :result :bool)))

(defspv OpIsNan (x)
  "Under :nan :fast an implementation may assume there are no NaNs."
  (:float (w) (fop w (x) (spv-fnan w x) :bits t :result :bool)))

(defspv OpIsInf (x)
  (:float (w) (fop w (x) (and (spv-fspecial w x) (not (spv-fnan w x))) :bits t :result :bool)))

;;; ---- conversions (correctly rounded, to nearest even)

(defspv OpConvertFToU (float-value)
  "Rounds toward 0. Behavior is undefined if the result type is not wide
   enough to hold the converted value (and for an infinity or NaN)."
  (:float (w rw)
    (fop w (float-value)
         (let ((i (truncate (fval w float-value))))
           (if (<= 0 i (ones rw)) i (spv-ub)))
         :bits t :result :int :rw rw
         :guard ((spv-fspecial w float-value) (spv-ub)))))

(defspv OpConvertFToS (float-value)
  "Rounds toward 0. Behavior is undefined if the result type is not wide
   enough to hold the converted value (and for an infinity or NaN)."
  (:float (w rw)
    (fop w (float-value)
         (let ((i (truncate (fval w float-value))))
           (if (<= (- (ash 1 (1- rw))) i (1- (ash 1 (1- rw)))) (wrap rw i) (spv-ub)))
         :bits t :result :int :rw rw
         :guard ((spv-fspecial w float-value) (spv-ub)))))

(defspv OpConvertSToF (signed-value)
  "Correctly rounded (to nearest even)."
  (:int (w rw) (fbits rw (ffloat rw (sext w signed-value)))))

(defspv OpConvertUToF (unsigned-value)
  "Correctly rounded (to nearest even)."
  (:int (w rw) (fbits rw (ffloat rw unsigned-value))))

(defspv OpFConvert (float-value)
  "To another float width: exact when widening, correctly rounded when
   narrowing."
  (:float (w rw) :require (/= w rw)
    (fop w (float-value) (ffloat rw float-value) :rw rw)))
