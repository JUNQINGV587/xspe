;;;; vax.lisp - the Alpha VAX floating point: F, G and D, their register and memory formats, arithmetic, compares, conversions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [AAH] 2.2.? and 4.7-4.9 *(unverified: from memory)*; the memory
;;;; layouts checked against [BINUTILS]'s gas/testsuite/gas/alpha/fp.s
;;;; (tests/isa/alpha).
;;;;
;;;; The formats. A VAX value is (-1)^s * 0.1f * 2^(e - bias): a hidden
;;;; leading 1 after the binary point, no denormals, no infinities, no
;;;; NaNs. e = 0 with s = 0 is zero, whatever the fraction (a "dirty
;;;; zero" reads as zero); e = 0 with s = 1 is a reserved operand.
;;;;
;;;;   F   8-bit exponent (bias 128), 23-bit fraction: 24 bits of precision
;;;;   G   11-bit exponent (bias 1024), 52-bit fraction: 53 bits
;;;;   D   8-bit exponent (bias 128), 55-bit fraction: 56 bits
;;;;
;;;; In memory each is a sequence of 16-bit words, the sign, the exponent
;;;; and the high fraction bits in the first word, lower fraction bits in
;;;; each next one; each word is little-endian. In a register:
;;;;
;;;;   G   the words in reverse order: sign 63, exponent 62-52, fraction
;;;;       51-0 (LDG and STG swap the four words of the quadword)
;;;;   D   the same swap: sign 63, exponent 62-55, fraction 54-0
;;;;   F   the G layout: the exponent widened to 11 bits as S's (but #xFF
;;;;       is #x47F, a number), the 23 fraction bits at 51-29 (LDF, ITOFF)
;;;;
;;;; The arithmetic. The Alpha computes F and G (and converts D) only; the
;;;; operands are exact values of the extended format of the core
;;;; (:ext68k: a 15-bit exponent and a stored integer bit, which holds every
;;;; VAX value exactly), the primitive rounds to the VAX precision in that
;;;; range (:ext68k/sgl, 24 bits, for F; :ext68k/p53, 53 bits, for G), and
;;;; the VAX range is this file's rule:
;;;;
;;;;   - a reserved operand is an invalid operation trap (INV); a divisor of
;;;;     zero a division by zero trap (DZE); the square root of a negative
;;;;     number INV
;;;;   - rounding: normal rounding is to nearest with ties away from zero
;;;;     (the primitives' :rna), /C toward zero
;;;;   - a result of an exponent above the format's is an overflow trap
;;;;     (OVF, always); below it an underflow, a trap with /U (UNF), else a
;;;;     true zero
;;;;   - a zero result is the true zero (all bits 0)
;;;;   - a trap leaves Fc UNPREDICTABLE: (undefined 64), as ieee.lisp
;;;;
;;;; There is no inexact exception in the VAX formats.

(in-package :isa.alpha)

;;; ---- register and memory formats --------------------------------------------------

;; the four 16-bit words of quadword Q in reverse order (LDG, STG)
(defmacro swap-words (q)
  (let ((g (gensym "Q")))
    `(let ((,g ,q))
       (logior (ash (bit-field ,g 0 16) 48) (ash (bit-field ,g 16 16) 32)
               (ash (bit-field ,g 32 16) 16) (bit-field ,g 48 16)))))

;; an F value in memory (a longword) in the register layout (LDF, ITOFF)
(defmacro f-mem-to-reg (l)
  (let ((g (gensym "L")))
    `(let ((,g ,l))
       (logior (ash (bit-at ,g 15) 63) (ash (widen-exp8 (bit-field ,g 7 8) nil) 52)
               (ash (bit-field ,g 0 7) 45) (ash (bit-field ,g 16 16) 29)))))

;; the memory longword of the register layout V (STF): the 8-bit exponent
;; is bit 62 followed by bits 58-52
(defmacro f-reg-to-mem (v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (logior (ash (bit-at ,g 63) 15) (ash (bit-at ,g 62) 14) (ash (bit-field ,g 52 7) 7)
               (bit-field ,g 45 7) (ash (bit-field ,g 29 16) 16)))))

;;; ---- to and from the extended format ------------------------------------------------
;;;
;;; :ext68k's value 1.m * 2^(E - 16383). A G (or F) register value of
;;; exponent e is 1.f * 2^(e - 1025): E = e + 15358. A D value of exponent
;;; e is 1.f * 2^(e - 129): E = e + 16254.

;; a reserved operand: s = 1, e = 0 (G and F layout, and D's: bits 62-55
;; are inside 62-52)
(defmacro vax-reserved-p (v d)
  `(and (= (bit-at ,v 63) 1) (= (bit-field ,v ,(if d 55 52) ,(if d 8 11)) 0)))

;; the G or F register value V as :ext68k bits (zero for e = 0)
(defmacro g-to-ext (v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (if (= (bit-field ,g 52 11) 0)
           0
           (logior (ash (bit-at ,g 63) 79) (ash (+ (bit-field ,g 52 11) 15358) 64)
                   (ash 1 63) (ash (bit-field ,g 0 52) 11))))))

;; the D register value V as :ext68k bits
(defmacro d-to-ext (v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (if (= (bit-field ,g 55 8) 0)
           0
           (logior (ash (bit-at ,g 63) 79) (ash (+ (bit-field ,g 55 8) 16254) 64)
                   (ash 1 63) (ash (bit-field ,g 0 55) 8))))))

;; the :ext68k value X (rounded to the format's precision) in format FMT
;; (:f :g :d): (vax-range fmt x) is 0 in range (or zero), 1 overflow, -1
;; underflow; (vax-bits fmt x) the register value of an X in range
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vax-layout (fmt)
    "the offset of E, the exponent range, its place, the fraction's shift, width and place"
    (ecase fmt
      (:g '(15358 1 2047 52 11 52 0))
      (:f '(15358 897 1151 52 40 23 29))
      (:d '(16254 1 255 55 8 55 0)))))

(defmacro vax-range (fmt x)
  (destructuring-bind (off lo hi pos fshift fw fpos) (vax-layout fmt)
    (declare (ignore pos fshift fw fpos))
    (let ((g (gensym "X")) (e (gensym "E")))
      `(let* ((,g ,x) (,e (- (bit-field ,g 64 15) ,off)))
         (cond ((= (wrap 64 ,g) 0) 0)
               ((> ,e ,hi) 1)
               ((< ,e ,lo) -1)
               (t 0))))))

(defmacro vax-bits (fmt x)
  (destructuring-bind (off lo hi pos fshift fw fpos) (vax-layout fmt)
    (declare (ignore lo hi))
    (let ((g (gensym "X")))
      `(let ((,g ,x))
         (if (= (wrap 64 ,g) 0)
             0
             (logior (ash (bit-at ,g 79) 63) (ash (- (bit-field ,g 64 15) ,off) ,pos)
                     (ash (bit-field ,g ,fshift ,fw) ,fpos)))))))

;; the result X (:ext68k bits, rounded) of format FMT written to Fc, or the
;; trap of its range (header)
(defmacro vax-finish (fmt x)
  `(let* ((x ,x) (range (vax-range ,fmt x)))
     (cond ((= range 1) (note-fpcr +sum-ovf+) (fp-trap +sum-ovf+))
           ((and (= range -1) (= (q-u) 1)) (note-fpcr +sum-unf+) (fp-trap +sum-unf+))
           (t (when (= range -1) (note-fpcr +sum-unf+))
              (set-reg f fc (if (= range 0) (vax-bits ,fmt x) 0))))))

(defmacro vax-inv-trap () `(progn (note-fpcr +sum-inv+) (fp-trap +sum-inv+)))

;;; ---- arithmetic -------------------------------------------------------------------

(defmacro vax-binop (op fmt &environment env)
  (let ((rm (ecase (static-value '(q-rnd) env) (0 :rtz) (2 :rna)))
        (efmt (if (eq fmt :f) :ext68k/sgl :ext68k/p53)))
    `(let ((a (reg f fa)) (b (reg f fb)))
       (cond ((or (vax-reserved-p a nil) (vax-reserved-p b nil)) (vax-inv-trap))
             ,@(when (eq op 'fdiv)
                 `(((= (bit-field b 52 11) 0) (note-fpcr +sum-dze+) (fp-trap +sum-dze+))))
             (t (vax-finish ,fmt (,op ,efmt ,rm (g-to-ext a) (g-to-ext b))))))))

(deffp addf (:doc "Add F_floating") (vax-binop fadd :f))
(deffp subf (:doc "Subtract F_floating") (vax-binop fsub :f))
(deffp mulf (:doc "Multiply F_floating") (vax-binop fmul :f))
(deffp divf (:doc "Divide F_floating") (vax-binop fdiv :f))
(deffp addg (:doc "Add G_floating") (vax-binop fadd :g))
(deffp subg (:doc "Subtract G_floating") (vax-binop fsub :g))
(deffp mulg (:doc "Multiply G_floating") (vax-binop fmul :g))
(deffp divg (:doc "Divide G_floating") (vax-binop fdiv :g))

;; FIX: the square roots of Fb
(defmacro vax-sqrt-op (fmt &environment env)
  (let ((rm (ecase (static-value '(q-rnd) env) (0 :rtz) (2 :rna)))
        (efmt (if (eq fmt :f) :ext68k/sgl :ext68k/p53)))
    `(let ((b (reg f fb)))
       (if (or (vax-reserved-p b nil) (and (= (bit-at b 63) 1) (/= (bit-field b 52 11) 0)))
           (vax-inv-trap)
           (vax-finish ,fmt (fsqrt ,efmt ,rm (g-to-ext b)))))))
(deffp sqrtf (:doc "Square Root F_floating") (vax-sqrt-op :f))
(deffp sqrtg (:doc "Square Root G_floating") (vax-sqrt-op :g))

;;; ---- compares ---------------------------------------------------------------------
;;;
;;; CMPGxx: Fc <- 0.5 in G (#x4000000000000000) when true, else 0.

(defmacro vax-cmp-op (pred)
  `(let ((a (reg f fa)) (b (reg f fb)))
     (if (or (vax-reserved-p a nil) (vax-reserved-p b nil))
         (vax-inv-trap)
         (set-reg f fc (if (= (,pred :ext68k (g-to-ext a) (g-to-ext b)) 1) #x4000000000000000 0)))))
(deffp cmpgeq (:doc "Compare G_floating Equal") (vax-cmp-op feq))
(deffp cmpglt (:doc "Compare G_floating Less Than") (vax-cmp-op flt))
(deffp cmpgle (:doc "Compare G_floating Less Than or Equal") (vax-cmp-op fle))

;;; ---- conversions ------------------------------------------------------------------

;; CVTGF, CVTDG, CVTGD: Fb of format FROM to TO, rounded to TO's precision
(defmacro vax-cvt-op (from to &environment env)
  (let ((rm (ecase (static-value '(q-rnd) env) (0 :rtz) (2 :rna)))
        (efmt (ecase to (:f :ext68k/sgl) (:g :ext68k/p53) (:d :ext68k))))
    `(let ((b (reg f fb)))
       (if (vax-reserved-p b ,(eq from :d))
           (vax-inv-trap)
           (vax-finish ,to (fcvt ,efmt :ext68k ,rm ,(if (eq from :d) '(d-to-ext b) '(g-to-ext b))))))))
(deffp cvtgf (:doc "Convert G_floating to F_floating") (vax-cvt-op :g :f))
(deffp cvtdg (:doc "Convert D_floating to G_floating") (vax-cvt-op :d :g))
(deffp cvtgd (:doc "Convert G_floating to D_floating") (vax-cvt-op :g :d))

;; CVTQF, CVTQG: the quadword integer Fb, rounded (always in range)
(defmacro vax-cvtq-op (to &environment env)
  (let ((rm (ecase (static-value '(q-rnd) env) (0 :rtz) (2 :rna)))
        (efmt (if (eq to :f) :ext68k/sgl :ext68k/p53)))
    `(vax-finish ,to (int-to-f ,efmt ,rm (sext 64 (reg f fb))))))
(deffp cvtqf (:doc "Convert Quadword to F_floating") (vax-cvtq-op :f))
(deffp cvtqg (:doc "Convert Quadword to G_floating") (vax-cvtq-op :g))

;; CVTGQ: G to a quadword integer, rounded; outside the quadword range the
;; low 64 bits and, with /V, an integer overflow trap (as CVTTQ)
(defmacro cvtgq-op (&environment env)
  (let ((rm (ecase (static-value '(q-rnd) env) (0 :rtz) (2 :rna))))
    `(let ((b (reg f fb)))
       (if (vax-reserved-p b nil)
           (vax-inv-trap)
           (let* ((z (fround-int :ext68k ,rm (g-to-ext b)))
                  (sig (fsig :ext68k z)) (e (funit-exp :ext68k z))
                  (n (if (= sig 0) 0 (+ (integer-length sig) e)))
                  (mag (if (>= e 64) 0 (wrap 64 (ash sig e))))
                  (neg (= (bit-at z 79) 1))
                  (ovf (if neg (or (> n 64) (and (= n 64) (/= mag #x8000000000000000))) (> n 63))))
             (set-reg f fc (wrap 64 (if neg (- mag) mag)))
             (when ovf
               (note-fpcr +sum-iov+)
               (when (= (q-u) 1)
                 (arith-trap :overflow (logior +sum-iov+ (if (= (q-s) 1) +sum-swc+ 0)) (+ 32 fc)))))))))
(deffp cvtgq (:doc "Convert G_floating to Quadword") (cvtgq-op))

;;; ---- loads, stores, ITOFF ---------------------------------------------------------

(defalpha ldf (:doc "Load F_floating") (set-reg f fa (f-mem-to-reg (ld 32 (mem-va)))))
(defalpha stf (:doc "Store F_floating") (st 32 (mem-va) (f-reg-to-mem (reg f fa))))
(defalpha ldg (:doc "Load G_floating (also D_floating)") (set-reg f fa (swap-words (ld 64 (mem-va)))))
(defalpha stg (:doc "Store G_floating (also D_floating)") (st 64 (mem-va) (swap-words (reg f fa))))
(defalpha itoff (:doc "Integer Register to Floating-Point Register, F_floating")
  (set-reg f fc (f-mem-to-reg (wrap 32 (reg r ra)))))
