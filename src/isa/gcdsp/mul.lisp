;;;; mul.lisp - the DSP's multiplies: into the product, with or without an accumulation.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GCDSPUM] 4.8 gives each operation; the product's write, its signedness
;;;; and which multiplies read SU are Dolphin's [DOLPHINDSP]
;;;; DSPIntMultiplier.cpp: MULX and its accumulating forms read SU through
;;;; the halves they take (two low halves unsigned, a low and a high mixed),
;;;; every other multiply is signed. An accumulating form first takes the
;;;; product as it was into $acR (added, moved, or rounded and moved), then
;;;; writes the new product; its flags are $acR's.

(in-package :isa.gcdsp)

;; $acR <- V (40 bits) after the product was written, the flags of $acR
(defmacro acc-flags-of (r v)
  (let ((z (gensym "R"))) `(let ((,z (sext 40 (wrap 40 ,v)))) (set-acc ,r ,z) (flags40 ,z))))

;; MULX's product of $ax0.S and $ax1.T (S, T: 0 the low half, 1 the high half): both low unsigned
;; and a low with a high mixed when SU is set ([DOLPHINDSP] MultiplyMulX)
(defmacro mulx-product (s tt)
  (let ((a (gensym "A")) (b (gensym "B")))
    `(let ((,a (if (= ,s 0) (ax-l 0) (ax-h 0))) (,b (if (= ,tt 0) (ax-l 1) (ax-h 1))))
       (cond ((and (= ,s 0) (= ,tt 0)) (multiply ,a ,b :su-unsigned))
             ((= ,s 0) (multiply ,a ,b :su-mixed))
             ((= ,tt 0) (multiply ,b ,a :su-mixed))
             (t (multiply ,a ,b :signed))))))

;; MADDX's and MSUBX's operands: $(0x18 + 2S) and $(0x19 + 2T), signed
(defmacro x-half (k s) `(if (= ,s 0) (ax-l ,k) (ax-h ,k)))

(defgcdsp mul (set-prod (multiply (ax-h s) (ax-l s) :signed)))
(defgcdsp mulaxh (set-prod (multiply (ax-h 0) (ax-h 0) :signed)))
(defgcdsp mulx (set-prod (mulx-product s tt)))
(defgcdsp mulc (set-prod (multiply (acc-m s) (ax-h tt) :signed)))

(defgcdsp mulac
  (let ((v (+ (acc r) (prod))))
    (set-prod (multiply (ax-l s) (ax-h s) :signed))
    (acc-flags-of r v)))
(defgcdsp mulmv
  (let ((v (prod)))
    (set-prod (multiply (ax-l s) (ax-h s) :signed))
    (acc-flags-of r v)))
(defgcdsp mulmvz
  (let ((v (prod-rounded)))
    (set-prod (multiply (ax-l s) (ax-h s) :signed))
    (acc-flags-of r v)))

(defgcdsp mulxac
  (let ((v (+ (acc r) (prod))))
    (set-prod (mulx-product s tt))
    (acc-flags-of r v)))
(defgcdsp mulxmv
  (let ((v (prod)))
    (set-prod (mulx-product s tt))
    (acc-flags-of r v)))
(defgcdsp mulxmvz
  (let ((v (prod-rounded)))
    (set-prod (mulx-product s tt))
    (acc-flags-of r v)))

(defgcdsp mulcac
  (let ((v (+ (acc r) (prod))))
    (set-prod (multiply (acc-m s) (ax-h tt) :signed))
    (acc-flags-of r v)))
(defgcdsp mulcmv
  (let ((v (prod)))
    (set-prod (multiply (acc-m s) (ax-h tt) :signed))
    (acc-flags-of r v)))
(defgcdsp mulcmvz
  (let ((v (prod-rounded)))
    (set-prod (multiply (acc-m s) (ax-h tt) :signed))
    (acc-flags-of r v)))

(defgcdsp madd (set-prod (+ (prod) (multiply (ax-l s) (ax-h s) :signed))))
(defgcdsp msub (set-prod (- (prod) (multiply (ax-l s) (ax-h s) :signed))))
(defgcdsp maddc (set-prod (+ (prod) (multiply (acc-m s) (ax-h tt) :signed))))
(defgcdsp msubc (set-prod (- (prod) (multiply (acc-m s) (ax-h tt) :signed))))
(defgcdsp maddx (set-prod (+ (prod) (multiply (x-half 0 s) (x-half 1 tt) :signed))))
(defgcdsp msubx (set-prod (- (prod) (multiply (x-half 0 s) (x-half 1 tt) :signed))))

;; the product cleared: its parts as the hardware leaves them, which add up to 0
;; ([DOLPHINDSP] clrp: l 0, m1 #xFFF0, h #xFF, m2 #x0010)
(defgcdsp clrp
  (set-reg prodl 0) (set-reg prodm1 #xFFF0) (set-reg prodh #xFF) (set-reg prodm2 #x0010))
