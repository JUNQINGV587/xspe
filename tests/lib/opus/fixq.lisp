;;;; fixq.lisp - the fixed-point primitives of src/lib/opus/fixq.lisp against their meaning.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each exact primitive against its rational meaning (MULT16_32_Q15 is
;;;; floor(a*b/2^15), RSHIFT_ROUND is floor(a/2^s + 1/2)), on the edges of
;;;; its operands' widths crossed with each other and on random operands of
;;;; an LCG with a fixed seed. Where the meaning does not fit the result's
;;;; width, the case is left out: the reference's C has no defined result
;;;; there either. MULT32_32_Q31 drops the product of the low halves, so it
;;;; is held to its bound, 0 <= a*b - r*2^31 < 4*2^31.
;;;;
;;;; The approximations (celt_rcp, celt_sqrt, celt_rsqrt_norm, celt_log2,
;;;; celt_exp2, celt_cos_norm, frac_div32, silk_lin2log, silk_log2lin,
;;;; silk_SQRT_APPROX, silk_DIV32_varQ, silk_INVERSE32_varQ) have no exact
;;;; meaning: each is run over its whole domain where that is small, else on
;;;; random operands, and gives an FNV-1a hash of its results, which must be
;;;; the hash of the same operands through the Appendix A code of [RFC6716]
;;;; (fixed-point build). The hashes of the golden file were checked so; the
;;;; test also holds each one to the error bound that the reference's
;;;; comments give, where they give one.

(in-package :lib.opus)

;;; ---- operands ---------------------------------------------------------------------------

(declaim (type u32 *seed* *hash*) (type u32 *cases* *bad*))
(defparameter *seed* 1)
(defparameter *hash* 0)
(defparameter *cases* 0)
(defparameter *bad* 0)

(defun rnd ()
  "the next value of the LCG (Numerical Recipes' constants)"
  (setq *seed* (wrap 32 (+ (* *seed* 1664525) 1013904223))))

(defun r32 () (sext 32 (rnd)))
(defun r16 () (sext 16 (ash (rnd) -16)))

(declaim (type (simple-array (signed-byte 32) (8)) *e16*)
         (type (simple-array (signed-byte 32) (16)) *e32*))
(defparameter *e16* (make-array 8 :element-type '(signed-byte 32)
                                  :initial-contents '(-32768 -32767 -16384 -1 0 1 16384 32767)))
(defparameter *e32* (make-array 16 :element-type '(signed-byte 32)
                                   :initial-contents '(#x-80000000 #x-7FFFFFFF -65536 -65535 -32769 -32768 -1 0
                                                       1 32767 32768 65535 65536 #x40000000 #x7FFFFFFE #x7FFFFFFF)))

(defun fnv (x)
  "fold the 32 low bits of X into *HASH*, FNV-1a by bytes"
  (declare (type (signed-byte 64) x))
  (let ((v (wrap 32 x)))
    (dotimes (i 4)
      (setq *hash* (wrap 32 (* (logxor *hash* (ldb (byte 8 (* 8 i)) v)) 16777619))))))

(defun start ()
  (setq *cases* 0 *bad* 0 *hash* 2166136261))

(defun report (name)
  (host-write-string name) (host-write-string ": ") (host-write-udec *cases*) (host-write-string " cases")
  (if (= *bad* 0)
      (host-write-string ", all as meant")
      (progn (host-write-string ", ") (host-write-udec *bad*) (host-write-string " differ")))
  (host-newline))

(defun report-hash (name)
  (host-write-string name) (host-write-string ": ") (host-write-udec *cases*) (host-write-string " cases, hash ")
  (host-write-hex *hash* 8)
  (unless (= *bad* 0) (host-write-string ", ") (host-write-udec *bad*) (host-write-string " outside the bound"))
  (host-newline))

(defmacro check (got want)
  `(progn (setq *cases* (+ *cases* 1))
          (unless (= ,got ,want) (setq *bad* (+ *bad* 1)))))

(defmacro fits32 (x) `(<= #x-80000000 ,x #x7FFFFFFF))

;; (over-16-32 (a b) body): BODY for A over the 16-bit edges and B over the 32-bit edges, then 20000 random pairs
(defmacro over-16-32 ((a b) &body body)
  `(progn
     (dotimes (i 8) (dotimes (j 16) (let ((,a (aref *e16* i)) (,b (aref *e32* j))) ,@body)))
     (dotimes (k 20000) (let ((,a (r16)) (,b (r32))) ,@body))))
(defmacro over-32-32 ((a b) &body body)
  `(progn
     (dotimes (i 16) (dotimes (j 16) (let ((,a (aref *e32* i)) (,b (aref *e32* j))) ,@body)))
     (dotimes (k 20000) (let ((,a (r32)) (,b (r32))) ,@body))))
(defmacro over-16-16 ((a b) &body body)
  `(progn
     (dotimes (i 8) (dotimes (j 8) (let ((,a (aref *e16* i)) (,b (aref *e16* j))) ,@body)))
     (dotimes (k 20000) (let ((,a (r16)) (,b (r16))) ,@body))))

;;; ---- the exact primitives ------------------------------------------------------------------

(defun exact-celt ()
  (start)
  (over-16-32 (a b) (check (mult16-32-q16 (fit s16 a) b) (floor (* a b) 65536)))
  (report "MULT16_32_Q16")
  (start)
  ;; also left out: 2*a*hi(b) = 2^31 (a and hi(b) both -2^15), where the reference's sum wraps twice
  (over-16-32 (a b) (let ((m (floor (* a b) 32768)))
                      (when (and (fits32 m) (fits32 (* 2 a (ash b -16))))
                        (check (mult16-32-q15 (fit s16 a) b) m))))
  (report "MULT16_32_Q15")
  (start)
  ;; B of 31 bits: MULT16_16 takes floor(b/2^15) as 16 bits
  (over-16-32 (a b) (let* ((c (r32)) (b (ash b -1)) (m (+ c (floor (* a b) 32768))))
                      (when (and (fits32 m) (fits32 (+ c (* a (ash b -15)))))
                        (check (mac16-32-q15 c (fit s16 a) b) m))))
  (report "MAC16_32_Q15")
  (start)
  (over-32-32 (a b) (when (and (fits32 (floor (* a b) #x80000000)) (fits32 (* 2 (ash a -16) (ash b -16)))
                               (fits32 (+ (* 2 (ash a -16) (ash b -16)) (floor (* (ash a -16) (logand b #xFFFF)) 32768))))
                      (let ((d (- (* a b) (* (mult32-32-q31 a b) #x80000000))))
                        (check (b2i (and (<= 0 d) (< d #x200000000))) 1))))
  (report "MULT32_32_Q31 (0 <= a*b - r*2^31 < 4*2^31)")
  (start)
  (over-16-16 (a b) (progn (check (mult16-16-q15 (fit s16 a) (fit s16 b)) (floor (* a b) 32768))
                           (check (mult16-16-p15 (fit s16 a) (fit s16 b)) (floor (+ (* a b) 16384) 32768))
                           (check (mult16-16-q14 (fit s16 a) (fit s16 b)) (floor (* a b) 16384))
                           (check (mult16-16-p14 (fit s16 a) (fit s16 b)) (floor (+ (* a b) 8192) 16384))
                           (check (mult16-16-q13 (fit s16 a) (fit s16 b)) (floor (* a b) 8192))
                           (check (mult16-16-p13 (fit s16 a) (fit s16 b)) (floor (+ (* a b) 4096) 8192))
                           (check (mult16-16-q11-32 (fit s16 a) (fit s16 b)) (floor (* a b) 2048))))
  (report "MULT16_16_Qn and _Pn (n 11, 13, 14, 15)")
  (start)
  (over-16-32 (s a) (let ((s (logand s 31)))
                      (when (fits32 (+ a (ash 1 s)))
                        (check (pshr32 a s) (if (= s 0) a (floor (+ a (ash 1 (- s 1))) (ash 1 s)))))))
  (report "PSHR32")
  (start)
  (over-16-32 (s a) (let ((s (- (mod s 63) 31)))
                      (when (fits32 (* a (ash 1 (max 0 (- s)))))
                        (check (vshr32 a s) (floor (* a (ash 1 (max 0 (- s)))) (ash 1 (max 0 s)))))))
  (report "VSHR32")
  (start)
  (over-32-32 (a b) (let ((x (logand a #x7FFFFFFF)))
                      (when (> x 0)
                        (check (b2i (and (<= (ash 1 (celt-ilog2 x)) x) (< x (ash 2 (celt-ilog2 x))))) 1))
                      (let ((v (wrap 32 b)))
                        (when (> v 0)
                          (let ((g (isqrt32 v)))
                            (check (b2i (and (<= (* g g) v) (< v (* (+ g 1) (+ g 1))))) 1))))))
  (report "celt_ilog2, isqrt32"))

(defun exact-silk ()
  (start)
  (over-16-32 (b a) (progn (check (smulwb a (fit s16 b)) (floor (* a b) 65536))
                           (check (smulwt a (ash b 16)) (floor (* a b) 65536))
                           (check (smulbt (fit s16 b) a) (* b (ash a -16)))
                           (check (smultt a (ash b 16)) (* (ash a -16) b))))
  (report "SMULWB, SMULWT, SMULBT, SMULTT")
  (start)
  ;; B of 32 to 17 bits, so that most products fit
  (over-32-32 (a b0) (let* ((b (ash b0 (- (logand a 15)))) (m (floor (* a b) 65536)))
                      (when (fits32 m) (check (smulww a b) m))
                      (let* ((c (r32)) (m (+ c m)))
                        (when (and (fits32 m) (fits32 (+ c (floor (* a (sext 16 b)) 65536))))
                          (check (smlaww c a b) m)))))
  (report "SMULWW, SMLAWW")
  (start)
  (over-32-32 (a b) (progn (check (smmul a b) (floor (* a b) #x100000000))
                           (check (smull a b) (* a b))))
  (report "SMMUL, SMULL")
  (start)
  (over-16-32 (s a) (let ((s (+ 1 (logand s 31))))
                      (when (< s 32)
                        (check (rshift-round a s) (floor (+ a (ash 1 (- s 1))) (ash 1 s)))
                        (check (rshift-round64 (* a 65536) (+ s 16)) (floor (+ (* a 65536) (ash 1 (+ s 15))) (ash 1 (+ s 16)))))))
  (report "RSHIFT_ROUND, RSHIFT_ROUND64")
  (start)
  (over-32-32 (a b) (progn (check (add-sat32 a b) (max #x-80000000 (min #x7FFFFFFF (+ a b))))
                           (check (sub-sat32 a b) (max #x-80000000 (min #x7FFFFFFF (- a b))))
                           (check (sat16 a) (max -32768 (min 32767 a)))
                           (check (add-sat16 (sext 16 a) (sext 16 b)) (max -32768 (min 32767 (+ (sext 16 a) (sext 16 b)))))))
  (report "ADD_SAT32, SUB_SAT32, SAT16, ADD_SAT16")
  (start)
  (over-16-32 (s a) (let ((s (logand s 31)))
                      ;; A is clamped to what shifts into 32 bits, then shifted
                      (check (lshift-sat32 a s) (* (max (floor #x-80000000 (ash 1 s)) (min (floor #x7FFFFFFF (ash 1 s)) a))
                                                   (ash 1 s)))))
  (report "LSHIFT_SAT32")
  (start)
  (over-16-32 (r a) (progn (check (silk-clz32 a) (if (< a 0) 0 (- 32 (integer-length a))))
                           (check (silk-ror32 a (- (mod r 63) 31))
                                  (let ((k (mod (- (mod r 63) 31) 32)) (v (wrap 32 a)))
                                    (sext 32 (logior (ash v (- k)) (wrap 32 (ash v (- 32 k)))))))))
  (report "CLZ32, ROR32")
  (start)
  (over-32-32 (s b) (check (silk-rand s) (- (mod (+ 907633515 (* s 196314165) #x80000000) #x100000000) #x80000000)))
  (report "RAND"))

;;; ---- the approximations -------------------------------------------------------------------

(defun approx ()
;; celt_rcp on random Q15 values
  (start) (setq *seed* 11)
  (dotimes (k 20000)
    (let* ((x (max 1 (ash (rnd) (- (logand k 31) 32)))) (x (fit (integer 1 #x7FFFFFFF) (min x #x7FFFFFFF)))
           (r (celt-rcp x)))
      (fnv r) (setq *cases* (+ *cases* 1))
      ;; |r*x - 2^31| <= 7.05346E-5*2^31 + 2^16*(1+7.1E-5) + x: the error of the 16 bits kept of X (below
      ;; 2^(i-15), times r < 2^31/2^i) and of the last shift (below one unit of r, times x) added to the
      ;; reference's
      (unless (<= (abs (- (* r x) #x80000000)) (+ 217100 x)) (setq *bad* (+ *bad* 1)))))
  (report-hash "celt_rcp")
  (start) (setq *seed* 12)
  (dotimes (k 20000)
    (let ((x (fit (integer 0 #x7FFFFFFF) (ash (rnd) (- (logand k 31) 32)))))
      (fnv (celt-sqrt x)) (setq *cases* (+ *cases* 1))))
  (report-hash "celt_sqrt")
  ;; celt_rsqrt_norm on its whole domain, held to its relative error 1.04956E-4: |r^2*x - 2^44| <= 2*1.04956E-4*2^44
  (start)
  (loop for x from 16384 to 65535 do
    (let ((r (celt-rsqrt-norm x)))
      (fnv r) (setq *cases* (+ *cases* 1))
      (unless (<= (abs (- (* r r x) #x100000000000)) 3692818000) (setq *bad* (+ *bad* 1)))))
  (report-hash "celt_rsqrt_norm")
  (start) (setq *seed* 13)
  (dotimes (k 20000)
    (let ((x (fit s32 (ash (wrap 31 (rnd)) (- (logand k 31) 31)))))
      (fnv (celt-log2 x)) (setq *cases* (+ *cases* 1))))
  (report-hash "celt_log2")
  (start)
  (loop for x from -32768 to 32767 do (fnv (celt-exp2 x)) (setq *cases* (+ *cases* 1)))
  (report-hash "celt_exp2")
  (start)
  (loop for x from 0 to #x1FFFF do (fnv (celt-cos-norm x)) (setq *cases* (+ *cases* 1)))
  (fnv (celt-cos-norm -1)) (fnv (celt-cos-norm #x7FFFFFFF))
  (report-hash "celt_cos_norm")
  (start) (setq *seed* 14)
  (dotimes (k 20000)
    (let ((a (fit s32 (ash (r32) (- (logand k 15)))))
          (b (fit (integer 1 #x7FFFFFFF) (max 1 (ash (wrap 31 (rnd)) (- (logand (ash k -4) 15)))))))
      ;; |a/b| below 1, the range of a Q31 result
      (when (< (abs a) b)
        (fnv (frac-div32 a b)) (setq *cases* (+ *cases* 1)))))
  (report-hash "frac_div32")
  (start) (setq *seed* 15)
  (dotimes (k 20000)
    (let ((x (fit (integer 1 #x7FFFFFFF) (max 1 (ash (wrap 31 (rnd)) (- (logand k 31)))))))
      (fnv (silk-lin2log x)) (fnv (silk-sqrt-approx x)) (setq *cases* (+ *cases* 1))))
  (report-hash "silk_lin2log, silk_SQRT_APPROX")
  (start)
  (loop for x from -1 to 3966 do (fnv (silk-log2lin x)) (setq *cases* (+ *cases* 1)))
  (report-hash "silk_log2lin")
  (start) (setq *seed* 16)
  (dotimes (k 20000)
    (let ((a (fit s32 (ash (r32) (- (logand k 15)))))
          (b (fit s32 (ash (r32) (- (logand (ash k -4) 15)))))
          (q (logand (ash k -8) 31)))
      ;; no -2^31 (silk_abs keeps it negative) and |b| >= 2^8: with Qres up to 31 for the quotient and 61 for
      ;; the inverse, the left shift of the result stays below 32 (the decoder's calls: Qres 16, 47, 30 to 46)
      (when (and (/= a #x-80000000) (/= b #x-80000000) (>= (abs b) 256))
        (fnv (silk-div32-varq a b q))
        (fnv (silk-inverse32-varq b (+ 1 (mod k 61))))
        (setq *cases* (+ *cases* 1)))))
  (report-hash "silk_DIV32_varQ, silk_INVERSE32_varQ"))

(define-entry main "main" ()
  (exact-celt)
  (exact-silk)
  (approx))

#-ctil (main)
