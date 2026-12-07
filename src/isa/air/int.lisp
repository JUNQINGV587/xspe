;;;; int.lisp - DEFAIR semantics of AIR integer, bitwise, comparison, select, and cast operations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.air)

;;; ---- Integer arithmetic

(defair add (a b) (:int (w) (wrap w (+ a b))))
(defair sub (a b) (:int (w) (wrap w (- a b))))
(defair mul (a b) (:int (w) (wrap w (* a b))))

(defair udiv (a b)
  "Unsigned division; UB if divisor is 0."
  (:int (w) (if (= b 0) (undefined-behavior) (floor a b))))

(defair urem (a b)
  "Unsigned remainder; UB if divisor is 0."
  (:int (w) (if (= b 0) (undefined-behavior) (mod a b))))

(defair sdiv (a b)
  "Signed division rounding toward 0; UB on div-by-0 or INT_MIN / -1."
  (:int (w)
    (if (or (= b 0) (and (= a (ash 1 (1- w))) (= b (ones w))))
        (undefined-behavior)
        (wrap w (truncate (sext w a) (sext w b))))))

(defair srem (a b)
  "Signed remainder matching dividend sign; UB as sdiv."
  (:int (w)
    (if (or (= b 0) (and (= a (ash 1 (1- w))) (= b (ones w))))
        (undefined-behavior)
        (wrap w (rem (sext w a) (sext w b))))))

;;; ---- Bitwise & shifts

(defair and (a b)
  (:int (w) (logand a b))
  (:bool (w) (logand a b)))

(defair or (a b)
  (:int (w) (logior a b))
  (:bool (w) (logior a b)))

(defair xor (a b)
  (:int (w) (logxor a b))
  (:bool (w) (logxor a b)))

(defair not (a)
  (:int (w) (wrap w (lognot a)))
  (:bool (w) (logxor a 1)))

(defair shl (a b)
  (:int (w) (if (>= b w) (undefined w) (wrap w (ash a b)))))

(defair lshr (a b)
  (:int (w) (if (>= b w) (undefined w) (ash a (- b)))))

(defair ashr (a b)
  (:int (w) (if (>= b w) (undefined w) (wrap w (ash (sext w a) (- b))))))

;;; ---- Integer air.* intrinsics

(defair air.clz (a)
  "Count leading zero bits."
  (:int (w) (clz w a)))

(defair air.ctz (a)
  "Count trailing zero bits."
  (:int (w) (ctz w a)))

(defair air.popcount (a)
  "Population count (number of set bits)."
  (:int (w) (popcnt w a)))

(defair air.reverse_bits (a)
  "Reverse bits in each component."
  (:int (w) (bitrev w a)))

(defair air.mulhi.u (a b)
  "High half of unsigned W x W product."
  (:int (w) (mulh w a b :unsigned)))

(defair air.mulhi.s (a b)
  "High half of signed W x W product."
  (:int (w) (mulh w a b :signed)))

(defair air.abs.s (a)
  (:int (w) (wrap w (abs (sext w a)))))

(defair air.min.u (a b) (:int (w) (if (< b a) b a)))
(defair air.max.u (a b) (:int (w) (if (< a b) b a)))
(defair air.min.s (a b) (:int (w) (if (< (sext w b) (sext w a)) b a)))
(defair air.max.s (a b) (:int (w) (if (< (sext w a) (sext w b)) b a)))

(defair air.clamp.u (x lo hi)
  (:int (w) (if (> lo hi) (undefined w) (if (< hi x) hi (if (< x lo) lo x)))))

(defair air.clamp.s (x lo hi)
  (:int (w)
    (if (> (sext w lo) (sext w hi))
        (undefined w)
        (if (< (sext w hi) (sext w x)) hi (if (< (sext w x) (sext w lo)) lo x)))))

;;; ---- Integer comparisons

(defair icmp.eq (a b) (:int (w) (b2i (= a b))) (:bool (w) (b2i (= a b))))
(defair icmp.ne (a b) (:int (w) (b2i (/= a b))) (:bool (w) (b2i (/= a b))))
(defair icmp.ugt (a b) (:int (w) (b2i (> a b))))
(defair icmp.uge (a b) (:int (w) (b2i (>= a b))))
(defair icmp.ult (a b) (:int (w) (b2i (< a b))))
(defair icmp.ule (a b) (:int (w) (b2i (<= a b))))
(defair icmp.sgt (a b) (:int (w) (b2i (> (sext w a) (sext w b)))))
(defair icmp.sge (a b) (:int (w) (b2i (>= (sext w a) (sext w b)))))
(defair icmp.slt (a b) (:int (w) (b2i (< (sext w a) (sext w b)))))
(defair icmp.sle (a b) (:int (w) (b2i (<= (sext w a) (sext w b)))))

;;; ---- Select & casts

(defair select (cond a b)
  "Scalar condition selects entire value; vector condition selects per lane."
  (:expand (vals rtype otypes lits)
    (declare (ignore lits))
    (let ((c (first vals)) (x (second vals)) (y (third vals)))
      (if (= (nth-value 2 (air-comp (first otypes))) 1)
          `(if (= ,c 1) ,x ,y)
          (air-componentwise-form vals otypes rtype '(w rw n)
                                  `(if (= ,c 1) ,x ,y))))))

(defair trunc (a)
  (:int (w rw) :require (> w rw) (wrap rw a)))

(defair zext (a)
  (:int (w rw) :require (< w rw) (wrap rw a))
  (:bool (w rw) (wrap rw a)))

(defair sext (a)
  (:int (w rw) :require (< w rw) (wrap rw (sext w a)))
  (:bool (w rw) (if (= a 1) (ones rw) 0)))

(defair bitcast (a)
  "Reinterpret bit pattern without changing bits."
  (:expand (vals rtype otypes lits)
    (declare (ignore lits))
    (unless (= (air-type-bits rtype) (air-type-bits (first otypes)))
      (error "bitcast width mismatch: ~S -> ~S" (first otypes) rtype))
    (first vals)))
