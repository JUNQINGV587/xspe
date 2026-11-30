;;;; sfp.lisp - exact IEEE 754 arithmetic on bit patterns, for the FPU and VMX.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; FPU results must be bit exact in every rounding mode, with the FPSCR's
;;;; inexact, rounded-up, overflow and underflow indications. Host floats
;;;; cannot give that portably (ECL traps on overflow, has one rounding mode
;;;; and no flags), so the arithmetic is done here with integers: an operand
;;;; is unpacked to (sign, exponent, significand), the exact result (or one
;;;; with a sticky bit below enough guard bits) is formed, and SF-ROUND rounds
;;;; it to single or double. Operands are always doubles: FPRs hold doubles,
;;;; and VMX singles are widened first (single->double is exact).
;;;;
;;;; The functions here see finite operands only; NaNs, infinities and the
;;;; invalid cases are the callers' business (fpu.lisp, vmx.lisp), because
;;;; the FPU and VMX treat them differently. Flags of the last operation go to
;;;; (ppu-fpx cpu): bit 0 inexact (FI), bit 1 rounded up in magnitude (FR),
;;;; bit 2 overflow, bit 3 underflow (tiny before rounding and inexact, the
;;;; PowerPC rule), bit 4 invalid integer conversion.
;;;;
;;;; Rounding modes as in FPSCR[RN]: 0 nearest even, 1 toward zero,
;;;; 2 toward +infinity, 3 toward -infinity.

(in-package :lps3.ppu)

(defconstant +fpx-fi+ 1)
(defconstant +fpx-fr+ 2)
(defconstant +fpx-ox+ 4)
(defconstant +fpx-ux+ 8)
(defconstant +fpx-cvi+ 16)

(defconstant +f64-qnan+ #x7FF8000000000000)   ; the default NaN
(defconstant +f64-inf+ #x7FF0000000000000)
(defconstant +f32-qnan+ #x7FC00000)

;;; double bit fields

(defmacro f64-sign (d) `(bit-at ,d 63))
(defmacro f64-expf (d) `(bit-field ,d 52 11))
(defmacro f64-frac (d) `(bit-field ,d 0 52))
(defmacro f64-nan-p (d) `(and (= (f64-expf ,d) 2047) (/= (f64-frac ,d) 0)))
(defmacro f64-snan-p (d) `(and (f64-nan-p ,d) (= (bit-at ,d 51) 0)))
(defmacro f64-inf-p (d) `(and (= (f64-expf ,d) 2047) (= (f64-frac ,d) 0)))
(defmacro f64-zero-p (d) `(= (wrap 63 ,d) 0))
(defmacro f64-quiet (d) `(logior ,d (ash 1 51)))
;; a finite double is (-1)^sign * sig * 2^exp
(defmacro f64-sig (d)
  (let ((v (gensym "D")))
    `(let ((,v ,d)) (if (= (f64-expf ,v) 0) (f64-frac ,v) (logior (f64-frac ,v) (ash 1 52))))))
(defmacro f64-exp (d)
  (let ((v (gensym "D")))
    `(let ((,v ,d)) (if (= (f64-expf ,v) 0) -1074 (- (f64-expf ,v) 1075)))))

;;; single <-> double formats

;; the double with the value of the single bits s; exact (a NaN keeps its
;; payload and stays signalling or quiet), as lfs and the VMX need it
(defun single->double (s)
  (declare (type (unsigned-byte 32) s))
  (let ((sign (ash (bit-at s 31) 63)) (e (bit-field s 23 8)) (f (bit-field s 0 23)))
    (cond ((= e 255) (logior sign +f64-inf+ (ash f 29)))
          ((/= e 0) (logior sign (ash (+ e 896) 52) (ash f 29)))
          ((= f 0) sign)
          (t (let ((n (integer-length f)))             ; f * 2^-149, normalized
               (logior sign (ash (+ n 873) 52) (wrap 52 (ash f (- 53 n)))))))))

;; stfs: the single bits stored for the double d (PowerISA Book I, "Floating-
;; Point Store Single"): bit selection for values in single range, zeros,
;; infinities and NaNs; denormalization below. No rounding. For exponents
;; under 874 the result is undefined; the denormalization gives 0 there.
(defun double->single-store (d)
  (declare (type (unsigned-byte 64) d))
  (let ((e (f64-expf d)))
    (if (or (> e 896) (= (wrap 63 d) 0))
        (logior (ash (bit-field d 62 2) 30) (bit-field d 29 30))
        (let ((shift (- 897 e)))                         ; >= 1
          (logior (ash (f64-sign d) 31)
                  (if (> shift 24) 0
                      (bit-field (ash (logior (ash 1 52) (f64-frac d)) (- shift)) 29 23)))))))

;; round the exact value (-1)^sign * sig * 2^exp (sig > 0, any width; a
;; sticky bit in bit 0 of an inexact sig is allowed when at least two bits lie
;; between it and the rounding position) to single (sgl = 1) or double; the
;; result is the bits of that format. Sets ppu-fpx.
(defun sf-round (cpu sgl sign exp sig rn)
  (declare (type ppu cpu) (type (unsigned-byte 1) sgl sign) (type (unsigned-byte 2) rn))
  (let* ((p (if (= sgl 1) 24 53))
         (emin (if (= sgl 1) -126 -1022))
         (bias (if (= sgl 1) 127 1023))
         (inf (ash (+ (* 2 bias) 1) (- p 1)))           ; magnitude bits of infinity
         (len (integer-length sig))
         (e (+ exp len -1))                             ; exponent of the leading bit
         (tiny (< e emin))
         (keep (if tiny (max -1 (- p (- emin e))) p))   ; significant bits kept
         (s (- len keep))
         (q (ash sig (- s)))
         (rbit (if (> s 0) (bit-field sig (- s 1) 1) 0))
         (sticky (if (> s 1) (b2i (/= (bit-field sig 0 (- s 1)) 0)) 0))
         (inexact (logior rbit sticky))
         (inc (case rn
                (0 (logand rbit (logior sticky (bit-at q 0))))
                (1 0)
                (2 (logand inexact (- 1 sign)))
                (t (logand inexact sign))))
         (q2 (+ q inc))
         (mag (if tiny q2 (+ (ash (+ e bias -1) (- p 1)) q2)))
         (flags (logior inexact (ash inc 1) (ash (logand (b2i tiny) inexact) 3))))
    (when (>= mag inf)                                  ; overflow
      ;; an infinite result is the value rounded up in magnitude (FR), the
      ;; largest finite one rounded down
      (let ((up (b2i (or (= rn 0) (and (= rn 2) (= sign 0)) (and (= rn 3) (= sign 1))))))
        (setq flags (logior +fpx-ox+ +fpx-fi+ (ash up 1))
              mag (if (= up 1) inf (- inf 1)))))
    (setf (ppu-fpx cpu) flags)
    (logior (ash sign (if (= sgl 1) 31 63)) mag)))

;; sf-round, the result as a double (a single result widened)
(defun sf-pack (cpu sgl sign exp sig rn)
  (declare (type ppu cpu) (type (unsigned-byte 1) sgl sign) (type (unsigned-byte 2) rn))
  (let ((r (sf-round cpu sgl sign exp sig rn)))
    (if (= sgl 1) (single->double r) r)))

;; a signed zero as a double
(defmacro f64-zero (sign) `(ash ,sign 63))

;; (-1)^sa * ma * 2^ea + (-1)^sb * mb * 2^eb, rounded; ma and mb may be zero
;; and have up to 106 bits (an exact product, for the fused multiply-add)
(defun sf-add-parts (cpu sgl rn sa ea ma sb eb mb)
  (declare (type ppu cpu) (type (unsigned-byte 1) sgl sa sb) (type (unsigned-byte 2) rn))
  (setf (ppu-fpx cpu) 0)
  (cond
    ((and (= ma 0) (= mb 0))
     ;; exact zero sum of zeros: -0 only for -0 + -0, or in round to -inf
     (f64-zero (if (= rn 3) (logior sa sb) (logand sa sb))))
    ((= ma 0) (sf-pack cpu sgl sb eb mb rn))
    ((= mb 0) (sf-pack cpu sgl sa ea ma rn))
    (t
     ;; normalize both to 106 bits (leading bit 105)
     (let* ((na (- 106 (integer-length ma))) (nb (- 106 (integer-length mb)))
            (xa (ash ma na)) (xb (ash mb nb)) (ya (- ea na)) (yb (- eb nb)))
       (when (< ya yb)                                  ; make a the larger exponent
         (rotatef xa xb) (rotatef ya yb) (rotatef sa sb))
       (let* ((d (- ya yb)) (big 0) (small 0) (e 0))
         (if (<= d 20)
             (setq big (ash xa d) small xb e yb)        ; exact, <= 126 bits
             ;; b lies wholly below the round position: keep its truncation
             ;; one bit up plus a sticky bit, so it sits strictly inside
             (let ((k (- d 20)))
               (setq big (ash xa 21)
                     small (if (>= k 106)
                               1
                               (logior (ash (ash xb (- k)) 1)
                                       (b2i (/= (bit-field xb 0 k) 0))))
                     e (- ya 21))))
         (if (= sa sb)
             (sf-pack cpu sgl sa e (+ big small) rn)
             (let ((diff (- big small)))
               (cond ((> diff 0) (sf-pack cpu sgl sa e diff rn))
                     ((< diff 0) (sf-pack cpu sgl sb e (- diff) rn))
                     (t (f64-zero (b2i (= rn 3))))))))))))

;; a + b for finite doubles
(defun sf-add (cpu sgl rn a b)
  (declare (type ppu cpu) (type (unsigned-byte 64) a b))
  (sf-add-parts cpu sgl rn (f64-sign a) (f64-exp a) (f64-sig a) (f64-sign b) (f64-exp b) (f64-sig b)))

;; a * b for finite doubles
(defun sf-mul (cpu sgl rn a b)
  (declare (type ppu cpu) (type (unsigned-byte 64) a b))
  (setf (ppu-fpx cpu) 0)
  (let ((s (logxor (f64-sign a) (f64-sign b))))
    (if (or (f64-zero-p a) (f64-zero-p b))
        (f64-zero s)
        (sf-pack cpu sgl s (+ (f64-exp a) (f64-exp b)) (* (f64-sig a) (f64-sig b)) rn))))

;; a * c + b for finite doubles, one rounding
(defun sf-fma (cpu sgl rn a c b)
  (declare (type ppu cpu) (type (unsigned-byte 64) a c b))
  (sf-add-parts cpu sgl rn (logxor (f64-sign a) (f64-sign c)) (+ (f64-exp a) (f64-exp c))
                (* (f64-sig a) (f64-sig c))
                (f64-sign b) (f64-exp b) (f64-sig b)))

;; a / b for finite doubles, b /= 0
(defun sf-div (cpu sgl rn a b)
  (declare (type ppu cpu) (type (unsigned-byte 64) a b))
  (setf (ppu-fpx cpu) 0)
  (let ((s (logxor (f64-sign a) (f64-sign b))))
    (if (f64-zero-p a)
        (f64-zero s)
        (let* ((ma (f64-sig a)) (mb (f64-sig b))
               (na (- 53 (integer-length ma))) (nb (- 53 (integer-length mb)))
               (x (ash ma (+ na 60))) (y (ash mb nb))
               (q (floor x y)) (r (- x (* q y))))
          ;; q has 60 or 61 bits; twice q plus a sticky bit
          (sf-pack cpu sgl s (- (+ (f64-exp a) (- na) -60 -1) (- (f64-exp b) nb))
                   (logior (ash q 1) (b2i (/= r 0))) rn)))))

;; the square root of a finite double a >= 0
(defun sf-sqrt (cpu sgl rn a)
  (declare (type ppu cpu) (type (unsigned-byte 64) a))
  (setf (ppu-fpx cpu) 0)
  (if (f64-zero-p a)
      a
      (let* ((m (f64-sig a)) (e (f64-exp a))
             (sh (- 112 (integer-length m))))
        (when (oddp (- e sh)) (setq sh (+ sh 1)))
        (let* ((x (ash m sh)) (r (isqrt x)) (rem (- x (* r r))))
          (sf-pack cpu sgl 0 (- (floor (- e sh) 2) 1) (logior (ash r 1) (b2i (/= rem 0))) rn)))))

;; the finite double d rounded to an integer of width bits (32 or 64),
;; signed (sgn = 1) or unsigned; out of range saturates and sets fpx bit 4
(defun sf-to-int (cpu d rn width sgn)
  (declare (type ppu cpu) (type (unsigned-byte 64) d) (type (unsigned-byte 2) rn))
  (setf (ppu-fpx cpu) 0)
  (let* ((sign (f64-sign d)) (m (f64-sig d)) (e (f64-exp d))
         (lo (if (= sgn 1) (- (ash 1 (- width 1))) 0))
         (hi (if (= sgn 1) (- (ash 1 (- width 1)) 1) (- (ash 1 width) 1)))
         (mag 0) (inexact 0) (inc 0))
    (cond ((= m 0))
          ((>= e 0) (setq mag (if (> e 64) (ash 1 70) (ash m e))))
          (t (let ((k (- e)))
               (if (> k 54)
                   (setq mag 0 inexact 1
                         inc (case rn (0 0) (1 0) (2 (- 1 sign)) (t sign)))
                   (let* ((q (ash m (- k)))
                          (rbit (bit-field m (- k 1) 1))
                          (sticky (b2i (/= (bit-field m 0 (- k 1)) 0))))
                     (setq inexact (logior rbit sticky)
                           inc (case rn
                                 (0 (logand rbit (logior sticky (bit-at q 0))))
                                 (1 0)
                                 (2 (logand inexact (- 1 sign)))
                                 (t (logand inexact sign)))
                           mag (+ q inc)))))))
    (let ((v (if (= sign 1) (- mag) mag)))
      (cond ((< v lo) (setf (ppu-fpx cpu) +fpx-cvi+) (wrap 64 lo))
            ((> v hi) (setf (ppu-fpx cpu) +fpx-cvi+) hi)
            (t (setf (ppu-fpx cpu) (logior inexact (ash inc 1))) (wrap 64 v))))))

;; the signed 64-bit integer v as a double (fcfid)
(defun sf-from-int (cpu sgl rn v)
  (declare (type ppu cpu) (type (signed-byte 64) v))
  (setf (ppu-fpx cpu) 0)
  (if (= v 0) 0 (sf-pack cpu sgl (b2i (< v 0)) 0 (abs v) rn)))
