;;;; float.lisp - SPU single and double precision, conversions, the FPSCR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Lane values are float bit patterns. Single precision follows the SPU's
;;;; own rules (extended range, flush to zero, truncation, +0 results,
;;;; saturation), double precision IEEE 754 with the per-lane rounding mode of
;;;; the FPSCR; both are exact on bits, see soft.lisp. The FPSCR exception
;;;; flags are not tracked yet (TODO).

;; the rounding mode of double lane i: FPSCR bits 20:21 (lane 0) and 22:23 (lane 1)
(defmacro dp-rm (i)
  `(bit-field (lane 32 (spu-fpscr cpu) 0) (- 10 (* 2 ,i)) 2))

;; the FPSCR bits that exist (the rest read as 0)
(defconstant +spu-fpscr-mask+ #x00000F0700003F0700003F0700000F07)

;;; ---- single precision ---------------------------------------------------------

(defspu fa :rr #x2c4 (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (spu-fa x y)) (gpr ra) (gpr rb))))
(defspu fs :rr #x2c5 (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (spu-fs x y)) (gpr ra) (gpr rb))))
(defspu fm :rr #x2c6 (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (spu-fm x y)) (gpr ra) (gpr rb))))
;; fused: ra * rb + rc, ra * rb - rc, rc - ra * rb, each with one truncation
(defspu fma :rrr #xe (rt ra rb rc)
  (setf (gpr rt) (vmap 32 (lambda (x y z) (spu-fma x y z)) (gpr ra) (gpr rb) (gpr rc))))
(defspu fms :rrr #xf (rt ra rb rc)
  (setf (gpr rt) (vmap 32 (lambda (x y z) (spu-fma x y (sf-neg +sf-spu+ z))) (gpr ra) (gpr rb) (gpr rc))))
(defspu fnms :rrr #xd (rt ra rb rc)
  (setf (gpr rt) (vmap 32 (lambda (x y z) (spu-fma (sf-neg +sf-spu+ x) y z)) (gpr ra) (gpr rb) (gpr rc))))

(defspu frest :rr #x1b8 (rt ra)
  (setf (gpr rt) (vmap 32 (lambda (x) (spu-frest x)) (gpr ra))))
(defspu frsqest :rr #x1b9 (rt ra)
  (setf (gpr rt) (vmap 32 (lambda (x) (spu-frsqest x)) (gpr ra))))
;; interpolate: rb is the estimate of frest/frsqest for ra. Those return the
;; full-precision result for now, so fi passes it through (TODO with them).
(defspu fi :rr #x3d4 (rt ra rb)
  (setf (gpr rt) (gpr rb)))

;; compares in the extended range; zero and denormals are equal to +-0
(defspu fceq :rr #x3c2 (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (lane-mask 32 (= (sf-key +sf-spu+ x) (sf-key +sf-spu+ y))))
                       (gpr ra) (gpr rb))))
(defspu fcgt :rr #x2c2 (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (lane-mask 32 (> (sf-key +sf-spu+ x) (sf-key +sf-spu+ y))))
                       (gpr ra) (gpr rb))))
(defspu fcmeq :rr #x3ca (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (lane-mask 32 (= (sf-key +sf-spu+ (bit-field x 0 31))
                                                         (sf-key +sf-spu+ (bit-field y 0 31)))))
                       (gpr ra) (gpr rb))))
(defspu fcmgt :rr #x2ca (rt ra rb)
  (setf (gpr rt) (vmap 32 (lambda (x y) (lane-mask 32 (> (sf-key +sf-spu+ (bit-field x 0 31))
                                                         (sf-key +sf-spu+ (bit-field y 0 31)))))
                       (gpr ra) (gpr rb))))

;;; ---- conversions with a scale (I8 holds 173 - scale or 155 - scale) ----------

(defun spu-f2i (x scale signed)
  "SPU single X times 2^SCALE truncated to a saturated 32-bit integer"
  (let* ((m (sf-mant +sf-spu+ x))
         (e (+ (sf-exp +sf-spu+ x) scale))
         (s (sf-sign +sf-spu+ x))
         (mag (cond ((= m 0) 0)
                    ((< e -24) 0)
                    (t (ash m (min e 40))))))    ; >= 2^63 saturates anyway
    (if signed
        (wrap 32 (saturate (- (ash 1 31)) (1- (ash 1 31)) (if (= s 1) (- mag) mag)))
        (if (= s 1) 0 (min mag #xFFFFFFFF)))))

(defun spu-i2f (x scale signed)
  "32-bit integer X (signed or not) divided by 2^SCALE, as an SPU single"
  (let* ((v (if signed (sext 32 x) x))
         (s (b2i (< v 0))))
    (if (= v 0) 0 (sf-round +sf-spu+ s (abs v) (- scale) +rm-zero+))))

(defspu cflts :ri8 #x1d8 (rt ra (rsub 173 i8))
  (setf (gpr rt) (vmap 32 (lambda (x) (spu-f2i x (- 173 i8) t)) (gpr ra))))
(defspu cfltu :ri8 #x1d9 (rt ra (rsub 173 i8))
  (setf (gpr rt) (vmap 32 (lambda (x) (spu-f2i x (- 173 i8) nil)) (gpr ra))))
(defspu csflt :ri8 #x1da (rt ra (rsub 155 i8))
  (setf (gpr rt) (vmap 32 (lambda (x) (spu-i2f x (- 155 i8) t)) (gpr ra))))
(defspu cuflt :ri8 #x1db (rt ra (rsub 155 i8))
  (setf (gpr rt) (vmap 32 (lambda (x) (spu-i2f x (- 155 i8) nil)) (gpr ra))))

;;; ---- double precision ----------------------------------------------------------

(defspu dfa :rr #x2cc (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dfa (lane 64 va i) (lane 64 vb i) (dp-rm i))))))
(defspu dfs :rr #x2cd (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dfa (lane 64 va i) (spu-dneg (lane 64 vb i)) (dp-rm i))))))
(defspu dfm :rr #x2ce (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dfm (lane 64 va i) (lane 64 vb i) (dp-rm i))))))
;; rt is the addend: ra * rb + rt, ra * rb - rt, -(ra * rb - rt), -(ra * rb + rt)
(defspu dfma :rr #x35c (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)) (vt (gpr rt)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dfma (lane 64 va i) (lane 64 vb i) (lane 64 vt i) (dp-rm i))))))
(defspu dfms :rr #x35d (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)) (vt (gpr rt)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dfma (lane 64 va i) (lane 64 vb i) (spu-dneg (lane 64 vt i))
                                            (dp-rm i))))))
(defspu dfnms :rr #x35e (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)) (vt (gpr rt)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dneg (spu-dfma (lane 64 va i) (lane 64 vb i)
                                                      (spu-dneg (lane 64 vt i)) (dp-rm i)))))))
(defspu dfnma :rr #x35f (rt ra rb)
  (let ((va (gpr ra)) (vb (gpr rb)) (vt (gpr rt)))
    (setf (gpr rt) (vlanes 64 (i) (spu-dneg (spu-dfma (lane 64 va i) (lane 64 vb i) (lane 64 vt i)
                                                      (dp-rm i)))))))

;; compares: false when either is a NaN; denormals compare as zero
(defmacro dcompare (test magnitude)
  `(let ((va (gpr ra)) (vb (gpr rb)))
     (setf (gpr rt)
           (vlanes 64 (i)
             (let ((x (lane 64 va i)) (y (lane 64 vb i)))
               (lane-mask 64 (and (not (sf-nan-p +sf-ieee-d+ x)) (not (sf-nan-p +sf-ieee-d+ y))
                                  (,test (spu-dkey ,(if magnitude '(bit-field x 0 63) 'x))
                                         (spu-dkey ,(if magnitude '(bit-field y 0 63) 'y))))))))))

(defspu dfceq :rr #x3c3 (rt ra rb) (dcompare = nil))
(defspu dfcgt :rr #x2c3 (rt ra rb) (dcompare > nil))
(defspu dfcmeq :rr #x3cb (rt ra rb) (dcompare = t))
(defspu dfcmgt :rr #x2cb (rt ra rb) (dcompare > t))

;; test special value; I7 bits: 0x40 NaN, 0x20 +inf, 0x10 -inf, 0x08 +0,
;; 0x04 -0, 0x02 +denormal, 0x01 -denormal
(defspu dftsv :ri7 #x3bf (rt ra i7)
  (setf (gpr rt)
        (vmap 64 (lambda (x)
                   (let ((s (bit-at x 63)) (e (bit-field x 52 11)) (f (bit-field x 0 52)))
                     (lane-mask 64 (or (and (logbitp 6 i7) (= e 2047) (/= f 0))
                                       (and (logbitp 5 i7) (= e 2047) (= f 0) (= s 0))
                                       (and (logbitp 4 i7) (= e 2047) (= f 0) (= s 1))
                                       (and (logbitp 3 i7) (= e 0) (= f 0) (= s 0))
                                       (and (logbitp 2 i7) (= e 0) (= f 0) (= s 1))
                                       (and (logbitp 1 i7) (= e 0) (/= f 0) (= s 0))
                                       (and (logbitp 0 i7) (= e 0) (/= f 0) (= s 1))))))
              (gpr ra))))

;; extend single (word lanes 0 and 2, read as IEEE) to double; a denormal
;; single becomes +0
(defun spu-s2d (x)
  (let ((e (bit-field x 23 8)) (f (bit-field x 0 23)) (s (bit-at x 31)))
    (cond ((and (= e 255) (/= f 0)) +f64-default-nan+)
          ((= e 255) (sf-inf +sf-ieee-d+ s))
          ((and (= e 0) (/= f 0)) 0)
          ((= e 0) (ash s 63))
          (t (logior (ash s 63) (ash (+ e (- 1023 127)) 52) (ash f 29))))))

;; round double to IEEE single by the lane's mode; words 1 and 3 become 0
(defun spu-d2s (x rm)
  (let ((f +sf-ieee-d+))
    (cond ((sf-nan-p f x) #x7FC00000)
          ((sf-inf-p f x) (sf-inf +sf-ieee-s+ (sf-sign f x)))
          ((= (sf-mant f x) 0) (ash (sf-sign f x) 31))
          (t (sf-round +sf-ieee-s+ (sf-sign f x) (sf-mant f x) (sf-exp f x) rm)))))

(defspu fesd :rr #x3b8 (rt ra)
  (let ((v (gpr ra)))
    (setf (gpr rt) (vlanes 64 (i) (spu-s2d (lane 32 v (* 2 i)))))))
(defspu frds :rr #x3b9 (rt ra)
  (let ((v (gpr ra)))
    (setf (gpr rt) (vlanes 64 (i) (ash (spu-d2s (lane 64 v i) (dp-rm i)) 32)))))

;;; ---- FPSCR ----------------------------------------------------------------

(defspu fscrrd :rr #x398 (rt)
  (setf (gpr rt) (spu-fpscr cpu)))
(defspu fscrwr :rr #x3ba (ra)
  (setf (spu-fpscr cpu) (logand (gpr ra) +spu-fpscr-mask+)))
