;;;; fpu.lisp - the VAX floating point: the F, D, G and H formats as DEC defines them, on core's IEEE primitives in the extended range.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Data Types" and "Floating-Point Instructions" *(unverified:
;;;; every fact of this file is from memory)*.
;;;;
;;;; The formats. A value is sign s, a biased exponent e and a fraction f:
;;;; (-1)^s * 0.1f * 2^(e - bias), the leading 1 hidden:
;;;;
;;;;   F  4 bytes  e 8 bits, bias 128    f 23 bits
;;;;   D  8 bytes  e 8 bits, bias 128    f 55 bits
;;;;   G  8 bytes  e 11 bits, bias 1024  f 52 bits
;;;;   H 16 bytes  e 15 bits, bias 16384 f 112 bits
;;;;
;;;; In memory (and in Rn, Rn+1 ...) the value is 16-bit words, each
;;;; little-endian, the most significant word first: the first word holds
;;;; s (bit 15), e and the leading bits of f; the next words the rest of f,
;;;; most significant first. (dec-canon fmt x) reverses the words, so that
;;;; s, e and f are contiguous from the top as in an IEEE layout.
;;;;
;;;; There are no infinities, NaNs or denormals. e = 0 with s = 0 is zero
;;;; whatever f is (a "dirty zero" reads as 0; a result is a true zero,
;;;; all bits 0); e = 0 with s = 1 is the reserved operand: an instruction
;;;; that reads one as a floating operand takes the reserved operand fault.
;;;;
;;;; Rounding: a rounded result is the exact result with 1 added at the bit
;;;; below the last fraction bit and then truncated, so to nearest with
;;;; ties away from zero (core's :rna); CVTFL and the other conversions to
;;;; an integer without R truncate. A result whose exponent is above the
;;;; format's is the floating overflow fault; below it, the floating
;;;; underflow fault when PSL<FU> is set, else a true zero; a division by
;;;; zero is the floating divide by zero fault. These are faults on the
;;;; four models: the destination is not written (model.lisp; the first
;;;; VAX-11/780 microcode trapped instead *(unverified)*).
;;;;
;;;; The arithmetic (docs/float.md): an F, D or G value is exact in the
;;;; 680x0's extended format (15-bit exponent, 64-bit significand), and
;;;; core's primitives round it at 24, 56 or 53 bits in that format's range
;;;; (:ext68k/sgl, :ext68k/p56, :ext68k/p53), which holds the DEC ranges;
;;;; the DEC range is checked after the rounding. H's 113 bits do not fit
;;;; the extended format: its moves, comparisons and conversions are exact
;;;; or rounded by fround-parts into F, D and G, but ADDH SUBH MULH DIVH
;;;; and ACBH are refused (+refused-h-arith+: core has no format of 113 bits
;;;; whose products fit its 128-bit integers). EMOD and POLY have no
;;;; semantics yet (refused as undescribed).
;;;;
;;;; The codes: N the sign and Z a zero of the result; V 0, C 0 (C kept by
;;;; the moves).

(in-package :isa.vax)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *dec-formats*
    '((:f 4 8 23 128 :ext68k/sgl) (:d 8 8 55 128 :ext68k/p56)
      (:g 8 11 52 1024 :ext68k/p53) (:h 16 15 112 16384 nil))
    "(format bytes exponent-bits fraction-bits bias core-format)")
  (defun dec-fmt (fmt) (or (assoc fmt *dec-formats*) (error "~S is not a DEC format" fmt)))
  (defun dec-bytes (fmt) (second (dec-fmt fmt)))
  (defun dec-we (fmt) (third (dec-fmt fmt)))
  (defun dec-wf (fmt) (fourth (dec-fmt fmt)))
  (defun dec-bias (fmt) (fifth (dec-fmt fmt)))
  (defun dec-core (fmt) (sixth (dec-fmt fmt)))
  (defun dec-bits (fmt) (* 8 (dec-bytes fmt))))

;; the words of X reversed (an involution: also back to the memory layout)
(defmacro dec-canon (fmt x)
  (let ((nw (/ (dec-bytes fmt) 2)) (v (gensym "X")))
    `(let ((,v ,x))
       (logior ,@(loop for i below nw collect `(ash (bit-field ,v ,(* 16 i) 16) ,(* 16 (- nw 1 i))))))))

(defmacro dec-sign (fmt x) (declare (ignore fmt)) `(bit-at ,x 15))
(defmacro dec-exp (fmt x) `(bit-field ,x ,(- 15 (dec-we fmt)) ,(dec-we fmt)))
(defmacro dec-frac (fmt x) `(bit-field (dec-canon ,fmt ,x) 0 ,(dec-wf fmt)))
(defmacro dec-sig (fmt x) `(logior ,(ash 1 (dec-wf fmt)) (dec-frac ,fmt ,x)))
(defmacro dec-reserved-p (fmt x) `(and (= (dec-sign ,fmt ,x) 1) (= (dec-exp ,fmt ,x) 0)))
;; the exponent of the unit of the significand: value = sig * 2^uexp
(defmacro dec-uexp (fmt x) `(- (dec-exp ,fmt ,x) ,(+ (dec-bias fmt) 1 (dec-wf fmt))))

;; the value of S, E and F in FMT's memory layout
(defmacro dec-make (fmt s e f)
  `(dec-canon ,fmt (logior (ash ,s ,(1- (dec-bits fmt))) (ash ,e ,(dec-wf fmt)) ,f)))

;; reserved operand faults for the floating operands XS of FMT
(defmacro dec-check ((fmt &rest xs) &body body)
  `(if (or ,@(mapcar (lambda (x) `(dec-reserved-p ,fmt ,x)) xs))
       (raise :reserved-operand)
       (progn ,@body)))

;; X (F, D or G, not reserved) in the extended format, exactly
(defmacro dec-to-ext (fmt x)
  (let ((v (gensym "X")))
    `(let ((,v ,x))
       (if (= (dec-exp ,fmt ,v) 0)
           0
           (logior (ash (dec-sign ,fmt ,v) 79)
                   (ash (+ (dec-exp ,fmt ,v) ,(- 16383 (dec-bias fmt) 1)) 64)
                   (ash (dec-sig ,fmt ,v) ,(- 63 (dec-wf fmt))))))))

;; BODY with R the DEC value of the extended Y, rounded already to FMT's
;; precision: an exponent past FMT's is the overflow fault, below it the
;; underflow fault (PSL<FU>) or a true zero
(defmacro with-dec-result ((r fmt y) &body body)
  (let ((v (gensym "Y")) (e (gensym "E")))
    `(let* ((,v ,y)
            (,e (- (bit-field ,v 64 15) ,(- 16383 (dec-bias fmt) 1))))
       (cond ((= (wrap 64 ,v) 0) (let ((,r 0)) ,@body))
             ((> ,e ,(1- (ash 1 (dec-we fmt)))) (float-fault +arith-flt-ovf+))
             ((< ,e 1)
              (if (= (reg-field psl fu) 1)
                  (float-fault +arith-flt-und+)
                  (let ((,r 0)) ,@body)))
             (t (let ((,r (dec-make ,fmt (bit-at ,v 79) ,e (bit-field ,v ,(- 63 (dec-wf fmt)) ,(dec-wf fmt)))))
                  ,@body))))))

;; the codes of a floating result R: N Z, V 0, C 0
(defmacro cc-float (fmt r)
  `(set-reg-fields psl n (dec-sign ,fmt ,r) z (b2i (= (dec-exp ,fmt ,r) 0)) v 0 c 0))

;; a signed integer ordered as the values of FMT (a zero, dirty or not, is 0)
(defmacro dec-key (fmt x)
  (let ((v (gensym "X")))
    `(let ((,v ,x))
       (if (= (dec-exp ,fmt ,v) 0)
           0
           (let ((m (bit-field (dec-canon ,fmt ,v) 0 ,(1- (dec-bits fmt)))))
             (if (= (dec-sign ,fmt ,v) 1) (- m) m))))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *dec-letters* '((f :f) (d :d) (g :g) (h :h)))
  (defun dec-name (fmt-string letter) (vax-name fmt-string letter)))

;; NAME-FMT (a format string of the format letter) for each of LETTERS,
;; the symbol FMT in the body that format's keyword
(defmacro def-float-family (fmt-string letters ops &body body)
  `(progn ,@(loop for l in letters
                  for k = (second (assoc l *dec-letters*))
                  collect `(defvax ,(dec-name fmt-string l) ,ops ,@(subst k 'fmt body)))))

;;; ---- moves, tests, comparisons -------------------------------------------------

(def-float-family "mov~A" (f d g h) (src dst)
  (:doc "MOVx src, dst: a dirty zero moves as a true zero, C kept")
  (dec-check (fmt src)
    (let ((r (if (= (dec-exp fmt src) 0) 0 src)))
      (put dst r)
      (set-reg-fields psl n (dec-sign fmt r) z (b2i (= (dec-exp fmt r) 0)) v 0))))

(def-float-family "mneg~A" (f d g h) (src dst)
  (:doc "MNEGx src, dst")
  (dec-check (fmt src)
    (let ((r (if (= (dec-exp fmt src) 0) 0 (logxor src #x8000))))
      (put dst r)
      (cc-float fmt r))))

(def-float-family "tst~A" (f d g h) (src)
  (:doc "TSTx src")
  (dec-check (fmt src) (cc-float fmt src)))

(def-float-family "cmp~A" (f d g h) (src1 src2)
  (:doc "CMPx src1, src2")
  (dec-check (fmt src1 src2)
    (let ((a (dec-key fmt src1)) (b (dec-key fmt src2)))
      (set-reg-fields psl n (b2i (< a b)) z (b2i (= a b)) v 0 c 0))))

;;; ---- arithmetic (F, D, G) ---------------------------------------------------------

;; OP (fadd fsub fmul fdiv) of the extended A and B in FMT's precision
(defmacro dec-op (fmt op a b)
  `(,op ,(dec-core fmt) :rna (dec-to-ext ,fmt ,a) (dec-to-ext ,fmt ,b)))

(defmacro def-float-op (fmt-string op letters two)
  `(def-float-family ,fmt-string ,letters ,(if two '(a dst) '(a b dst))
     (:doc ,(format nil "~A, the result rounded" fmt-string))
     (dec-check (fmt a ,(if two 'dst 'b))
       ,(let ((x (if two 'dst 'b)))
          `(if ,(if (eq op 'fdiv) `(= (dec-exp fmt a) 0) nil)
               (float-fault +arith-flt-div+)
               (with-dec-result (r fmt (dec-op fmt ,op ,x a))
                 (put dst r)
                 (cc-float fmt r)))))))

(def-float-op "add~A2" fadd (f d g) t)
(def-float-op "add~A3" fadd (f d g) nil)
(def-float-op "sub~A2" fsub (f d g) t)
(def-float-op "sub~A3" fsub (f d g) nil)
(def-float-op "mul~A2" fmul (f d g) t)
(def-float-op "mul~A3" fmul (f d g) nil)
(def-float-op "div~A2" fdiv (f d g) t)
(def-float-op "div~A3" fdiv (f d g) nil)

;; H: refused (header)
(defmacro def-h-refused (&rest names)
  `(progn ,@(loop for (n . ops) in names
                  collect `(defvax ,n ,ops (:doc "H_floating arithmetic: refused (fpu.lisp)")
                             (refuse +refused-h-arith+)))))
(def-h-refused (addh2 a b) (addh3 a b c) (subh2 a b) (subh3 a b c) (mulh2 a b) (mulh3 a b c)
               (divh2 a b) (divh3 a b c) (acbh a b c d))

;; ACBx limit, add, index, displ: index <- index + add (rounded), the loop
;; on while index <= limit (add >= 0) or index >= limit (add < 0)
(def-float-family "acb~A" (f d g) (limit add index dst)
  (:doc "ACBx limit, add, index.m, displ.bw")
  (dec-check (fmt limit add index)
    (with-dec-result (r fmt (dec-op fmt fadd index add))
      (put index r)
      (set-reg-fields psl n (dec-sign fmt r) z (b2i (= (dec-exp fmt r) 0)) v 0)
      (when (if (= (dec-sign fmt add) 0)
                (<= (dec-key fmt r) (dec-key fmt limit))
                (>= (dec-key fmt r) (dec-key fmt limit)))
        (branch-to dst)))))

;;; ---- conversions ---------------------------------------------------------------------

;; FROM to TO with no rounding (TO's fraction at least as wide, its range
;; holding FROM's)
(defmacro def-cvt-exact (name from to)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A: exact" name))
     (dec-check (,from src)
       (let ((r (if (= (dec-exp ,from src) 0)
                    0
                    (dec-make ,to (dec-sign ,from src) (+ (dec-exp ,from src) ,(- (dec-bias to) (dec-bias from)))
                              (ash (dec-frac ,from src) ,(- (dec-wf to) (dec-wf from)))))))
         (put dst r)
         (cc-float ,to r)))))

(def-cvt-exact cvtfd :f :d) (def-cvt-exact cvtfg :f :g) (def-cvt-exact cvtfh :f :h)
(def-cvt-exact cvtdh :d :h) (def-cvt-exact cvtgh :g :h)

;; FROM to TO rounded: the exact parts rounded to TO's precision
(defmacro def-cvt-round (name from to)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A: rounded" name))
     (dec-check (,from src)
       (with-dec-result (r ,to (if (= (dec-exp ,from src) 0)
                                   0
                                   (fround-parts ,(dec-core to) :rna (dec-sign ,from src)
                                                 (dec-uexp ,from src) (dec-sig ,from src))))
         (put dst r)
         (cc-float ,to r)))))

(def-cvt-round cvtdf :d :f) (def-cvt-round cvtgf :g :f)
(def-cvt-round cvthf :h :f) (def-cvt-round cvthd :h :d) (def-cvt-round cvthg :h :g)

;; an integer of N bits to FMT, rounded (F) or exact
(defmacro def-cvt-from-int (name n fmt)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A" name))
     (let* ((i (sext ,n src)) (m (abs i)) (s (b2i (< i 0))))
       ,(if (eq fmt :h)
            `(let ((r (if (= m 0) 0
                          (let ((l (integer-length m)))
                            (dec-make :h s (+ l ,(dec-bias :h)) (wrap 112 (ash m (- 113 l))))))))
               (put dst r)
               (cc-float :h r))
            `(with-dec-result (r ,fmt (if (= m 0) 0 (fround-parts ,(dec-core fmt) :rna s 0 m)))
               (put dst r)
               (cc-float ,fmt r))))))

(def-cvt-from-int cvtbf 8 :f) (def-cvt-from-int cvtwf 16 :f) (def-cvt-from-int cvtlf 32 :f)
(def-cvt-from-int cvtbd 8 :d) (def-cvt-from-int cvtwd 16 :d) (def-cvt-from-int cvtld 32 :d)
(def-cvt-from-int cvtbg 8 :g) (def-cvt-from-int cvtwg 16 :g) (def-cvt-from-int cvtlg 32 :g)
(def-cvt-from-int cvtbh 8 :h) (def-cvt-from-int cvtwh 16 :h) (def-cvt-from-int cvtlh 32 :h)

;; FMT to an integer of N bits, truncated (ROUND nil) or rounded to nearest,
;; ties away; the low N bits written, V (and the integer overflow trap)
;; when the integer does not fit
(defmacro def-cvt-to-int (name fmt n round)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A" name))
     (dec-check (,fmt src)
       (if (= (dec-exp ,fmt src) 0)
           (progn (put dst 0) (set-reg-fields psl n 0 z 1 v 0 c 0))
           (let* ((s (dec-sign ,fmt src)) (u (dec-uexp ,fmt src)) (sig (dec-sig ,fmt src))
                  (big (>= u 32))
                  (mag (cond ((>= u 0) (if big 0 (ash (wrap 32 sig) u)))
                             (t ,(if round
                                     `(if (< u -150) 0 (ash (+ sig (ash 1 (- -1 u))) u))
                                     `(if (< u -150) 0 (ash sig u))))))
                  (fits (and (not big)
                             (if (>= u 0)
                                 (<= (+ (integer-length sig) u) ,(1- n))
                                 (<= mag ,(1- (ash 1 (1- n)))))))
                  (exact-min (and (not big) (= s 1)
                                  (if (>= u 0) (and (= (logcount sig) 1) (= (+ (integer-length sig) u) ,n))
                                      (= mag ,(ash 1 (1- n))))))
                  (r (wrap ,n (if (= s 1) (- mag) mag))))
             (put dst r)
             (set-reg-fields psl n (msb ,n r) z (zbit r) v (b2i (not (or fits exact-min))) c 0)
             (overflow-trap))))))

(def-cvt-to-int cvtfb :f 8 nil) (def-cvt-to-int cvtfw :f 16 nil) (def-cvt-to-int cvtfl :f 32 nil)
(def-cvt-to-int cvtrfl :f 32 t)
(def-cvt-to-int cvtdb :d 8 nil) (def-cvt-to-int cvtdw :d 16 nil) (def-cvt-to-int cvtdl :d 32 nil)
(def-cvt-to-int cvtrdl :d 32 t)
(def-cvt-to-int cvtgb :g 8 nil) (def-cvt-to-int cvtgw :g 16 nil) (def-cvt-to-int cvtgl :g 32 nil)
(def-cvt-to-int cvtrgl :g 32 t)
(def-cvt-to-int cvthb :h 8 nil) (def-cvt-to-int cvthw :h 16 nil) (def-cvt-to-int cvthl :h 32 nil)
(def-cvt-to-int cvtrhl :h 32 t)
