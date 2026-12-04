;;;; fpu.lisp - the SH-4 FPU: FPSCR and its banks, FMOV, the IEEE operations, and FIPR, FTRV, FSCA, FSRRA bit for bit.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH4SM] 6 and 9 *(unverified)*, [MAME] sh4.cpp. The registers: fr is
;;;; the bank in use (FR0-FR15), xf the other (XF0-XF15); a change of
;;;; FPSCR.FR exchanges them (SET-FPSCR). DRn is FR(n):FR(n+1), FR(n) the
;;;; high half; XDn is XF(n):XF(n+1). FPSCR.PR selects single (0) or
;;;; double (1) precision, FPSCR.SZ the 32-bit (0) or the pair (1) FMOV.
;;;; With PR = 1 an odd register number is read as the even one below it
;;;; (MAME's n & 14). FMOV of a pair: FR(2n) at the address, FR(2n+1) at
;;;; the address + 4, in either byte order [MAME] sh4.cpp FMOVMRIFR.
;;;;
;;;; The IEEE operations are core's primitives (docs/float.md) with the
;;;; SH-4's rules around them:
;;;;
;;;; - FPSCR.RM: 0 to nearest, 1 toward zero (2 and 3 reserved: to
;;;;   nearest, as [MAME] sh4.cpp feround_source);
;;;; - a NaN: the SH-4 marks a signaling NaN with the top fraction bit set
;;;;   (IEEE's quiet bit) [MAME] sh4fpu.cpp; a NaN result is its qNaN,
;;;;   #x7FBFFFFF (single) or #x7FF7FFFFFFFFFFFF (double);
;;;; - FPSCR.DN = 1: a denormal operand is a zero of its sign, a denormal
;;;;   result a zero; DN = 0: a denormal operand is an FPU error, which
;;;;   always traps [SH4SM] 6.? *(unverified)*: refused (+refused-fpu-trap+);
;;;; - the cause field (I 0, U 1, O 2, Z 3, V 4, E 5 of bits 17-12) is
;;;;   replaced and the flag field (bits 6-2) gains the same bits.
;;;;   LLE: the IEEE operations' cause and flags are in the LLE build only;
;;;;   a game does not read them. The HLE build leaves them and refuses an
;;;;   operation when an enable bit is set (it cannot tell whether it traps).
;;;;   A cause that an enable bit (or E) selects is an FPU exception trap,
;;;;   which is refused (+refused-fpu-trap+): not described yet.
;;;;
;;;; FIPR, FTRV, FSCA, FSRRA are not IEEE operations. They are translated
;;;; bit for bit from [MAME] sh4fpu.cpp (MIT license, below), the model of
;;;; the hardware's Booth multipliers, with its tables; with PR = 1 they
;;;; do nothing. Their cause and flags are in both builds (they cost
;;;; nothing more).
;;;;
;;;; The parts from sh4fpu.cpp: license:MIT, copyright-holders: Stefanos
;;;; Kornilios Mitsis Poiitidis, R. Belmont. Derived from
;;;; https://gist.github.com/skmp/4bd7b38149fc455978b5104201573236 .
;;;;
;;;; Permission is hereby granted, free of charge, to any person obtaining
;;;; a copy of this software and associated documentation files (the
;;;; "Software"), to deal in the Software without restriction, including
;;;; without limitation the rights to use, copy, modify, merge, publish,
;;;; distribute, sublicense, and/or sell copies of the Software, and to
;;;; permit persons to whom the Software is furnished to do so, subject to
;;;; the following conditions: The above copyright notice and this
;;;; permission notice shall be included in all copies or substantial
;;;; portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT
;;;; WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO
;;;; THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;;;; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
;;;; LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
;;;; OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
;;;; WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

(in-package :isa.sh)

(defconstant +sh-qnan32+ #x7FBFFFFF)
(defconstant +sh-qnan64+ #x7FF7FFFFFFFFFFFF)
(defconstant +cause-i+ 1)
(defconstant +cause-u+ 2)
(defconstant +cause-o+ 4)
(defconstant +cause-z+ 8)
(defconstant +cause-v+ 16)
(defconstant +cause-e+ 32)

;;; ---- FPSCR and the registers -------------------------------------------------------

;; a write of FPSCR: its 22 bits; a change of FR exchanges the banks
(defshfn set-fpscr (v)
  (let ((new (logand v #x003FFFFF)))
    (when (/= (bit-field new 21 1) (reg-field fpscr frbit))
      (dotimes (i 16)
        (let ((x (reg fr i)))
          (set-reg fr i (reg xf i))
          (set-reg xf i x))))
    (set-reg fpscr new)
    0))

(defmacro pr-p () `(= (reg-field fpscr prbit) 1))
(defmacro sz-p () `(= (reg-field fpscr szbit) 1))
(defmacro dn-p () `(= (reg-field fpscr dn) 1))
;; core's rounding code of FPSCR.RM: 0 :rne, 2 :rtz
(defmacro sh-rm () `(if (= (reg-field fpscr rm) 1) 2 0))

(defmacro dr (i) `(logior (ash (reg fr ,i) 32) (reg fr (+ ,i 1))))
(defmacro set-dr (i v)
  (let ((g (gensym "V")))
    `(let ((,g ,v)) (set-reg fr ,i (bit-field ,g 32 32)) (set-reg fr (+ ,i 1) (bit-field ,g 0 32)))))

;; the SH-4's signaling NaN (header)
(defmacro sh-snan-p (fmt a)
  `(and (fnan-p ,fmt ,a) (logbitp ,(if (eq fmt :f32) 22 51) ,a)))
(defmacro sh-qnan (fmt) (if (eq fmt :f32) '+sh-qnan32+ '+sh-qnan64+))

;; core's fflags mask (invalid 1, divide 2, overflow 4, underflow 8,
;; inexact 16) as the SH-4's cause bits
(defmacro cause-of (f)
  (let ((g (gensym "F")))
    `(let ((,g ,f))
       (logior (if (logtest ,g 16) +cause-i+ 0) (if (logtest ,g 8) +cause-u+ 0) (if (logtest ,g 4) +cause-o+ 0)
               (if (logtest ,g 2) +cause-z+ 0) (if (logtest ,g 1) +cause-v+ 0)))))

;; record CAUSE in FPSCR, or refuse its trap (header)
(defmacro set-cause (cause)
  (let ((g (gensym "C")))
    `(let ((,g ,cause))
       (when (/= (logand ,g (logior (reg-field fpscr enables) +cause-e+)) 0)
         (refuse +refused-fpu-trap+))
       (set-reg fpscr (logior (logand (reg fpscr) (lognot #x3F000)) (ash ,g 12)
                              (logand (reg fpscr) #x7C) (ash (logand ,g 31) 2))))))

;; the cause of an IEEE operation: LLE only (header)
(defmacro ieee-cause (cause)
  `(build-case
    (:hle (when (/= (reg-field fpscr enables) 0) (refuse +refused-fpu-trap+)))
    (t (set-cause ,cause))))

;; DN = 0 and a denormal operand: an FPU error (header)
(defmacro denormal-check (fmt &rest xs)
  `(when (and (not (dn-p)) (or ,@(mapcar (lambda (x) `(fsubnormal-p ,fmt ,x)) xs)))
     (refuse +refused-fpu-trap+)))

;; the result of the IEEE operation (OP FMT rm . ARGS) on the operands
;; ARGS (bit patterns) by the rules of the header: -> the value; its
;; cause recorded (LLE)
(defmacro ieee-op (op fmt &rest args)
  (let ((vs (loop for nil in args collect (gensym "X"))) (r (gensym "R")))
    `(let ,(loop for v in vs for a in args collect `(,v (if (dn-p) (fdaz ,fmt ,a) ,a)))
       (denormal-check ,fmt ,@vs)
       (if (or ,@(mapcar (lambda (v) `(fnan-p ,fmt ,v)) vs))
           (progn (ieee-cause (if (or ,@(mapcar (lambda (v) `(sh-snan-p ,fmt ,v)) vs)) +cause-v+ 0))
                  (sh-qnan ,fmt))
           (let ((,r (,op ,fmt (sh-rm) ,@vs)))
             (ieee-cause (cause-of (fflags ,op ,fmt (sh-rm) ,@vs)))
             (cond ((fnan-p ,fmt ,r) (sh-qnan ,fmt))
                   ((dn-p) (fftz ,fmt ,r))
                   (t ,r)))))))

;;; ---- the moves ---------------------------------------------------------------------

(defsh lds.m.fpscr (:doc "LDS Rm,FPSCR") (:fpu) (mcall set-fpscr (reg r m)))
(defsh lds.l.pim.fpscr (:doc "LDS.L @Rm+,FPSCR") (:fpu)
  (let* ((a (reg r m)) (v (rd 32 a)))
    (set-reg r m (wrap 32 (+ a 4)))
    (mcall set-fpscr v)))
(defsh sts.fpscr.n (:doc "STS FPSCR,Rn") (:fpu) (set-reg r n (reg fpscr)))
(defsh sts.l.fpscr.pdn (:doc "STS.L FPSCR,@-Rn") (:fpu)
  (let ((a (wrap 32 (- (reg r n) 4)))) (wr 32 a (reg fpscr)) (set-reg r n a)))
(defsh lds.m.fpul (:doc "LDS Rm,FPUL") (:fpu) (set-reg fpul (reg r m)))
(defsh lds.l.pim.fpul (:doc "LDS.L @Rm+,FPUL") (:fpu)
  (let* ((a (reg r m)) (v (rd 32 a)))
    (set-reg r m (wrap 32 (+ a 4)))
    (set-reg fpul v)))
(defsh sts.fpul.n (:doc "STS FPUL,Rn") (:fpu) (set-reg r n (reg fpul)))
(defsh sts.l.fpul.pdn (:doc "STS.L FPUL,@-Rn") (:fpu)
  (let ((a (wrap 32 (- (reg r n) 4)))) (wr 32 a (reg fpul)) (set-reg r n a)))

(defsh flds.frn.fpul (:doc "FLDS FRm,FPUL") (:fpu) (set-reg fpul (reg fr n)))
(defsh fsts.fpul.frn (:doc "FSTS FPUL,FRn") (:fpu) (set-reg fr n (reg fpul)))
(defsh fldi0.frn (:doc "FLDI0 FRn") (:fpu) (set-reg fr n 0))
(defsh fldi1.frn (:doc "FLDI1 FRn") (:fpu) (set-reg fr n #x3F800000))
(defsh frchg (:doc "FRCHG: FPSCR.FR inverted, the banks exchanged") (:fpu)
  (mcall set-fpscr (logxor (reg fpscr) #x200000)))
(defsh fschg (:doc "FSCHG: FPSCR.SZ inverted") (:fpu)
  (set-reg fpscr (logxor (reg fpscr) #x100000)))

;; the pair I (SZ = 1): even, DR(I) in fr; odd, XD(I - 1) in xf
(defmacro pair-hi (i) `(if (= (logand ,i 1) 0) (reg fr ,i) (reg xf (logand ,i 14))))
(defmacro pair-lo (i) `(if (= (logand ,i 1) 0) (reg fr (+ ,i 1)) (reg xf (logior ,i 1))))
(defmacro set-pair (i hi lo)
  `(if (= (logand ,i 1) 0)
       (progn (set-reg fr ,i ,hi) (set-reg fr (+ ,i 1) ,lo))
       (progn (set-reg xf (logand ,i 14) ,hi) (set-reg xf (logior ,i 1) ,lo))))

(defsh fmov.frm.frn (:doc "FMOV FRm,FRn (SZ = 0), FMOV DRm/XDm,DRn/XDn (SZ = 1)") (:fpu)
  (if (sz-p)
      (let ((hi (pair-hi m)) (lo (pair-lo m))) (set-pair n hi lo))
      (set-reg fr n (reg fr m))))

;; a load of FRn (SZ = 0) or the pair n (SZ = 1) from A; -> the bytes
(defmacro fload (a)
  `(if (sz-p)
       (let* ((hi (rd 32 ,a)) (lo (rd 32 (wrap 32 (+ ,a 4))))) (set-pair n hi lo) 8)
       (progn (set-reg fr n (rd 32 ,a)) 4)))
;; a store of FRm or the pair m at A
(defmacro fstore (a)
  `(if (sz-p)
       (progn (wr 32 ,a (pair-hi m)) (wr 32 (wrap 32 (+ ,a 4)) (pair-lo m)))
       (wr 32 ,a (reg fr m))))

(defsh fmov.atm.frn (:doc "FMOV.S @Rm,FRn; FMOV @Rm,DRn/XDn") (:fpu) (fload (reg r m)))
(defsh fmov.r0m.frn (:doc "FMOV.S @(R0,Rm),FRn; FMOV @(R0,Rm),DRn/XDn") (:fpu)
  (fload (wrap 32 (+ (reg r 0) (reg r m)))))
(defsh fmov.pim.frn (:doc "FMOV.S @Rm+,FRn; FMOV @Rm+,DRn/XDn") (:fpu)
  (let* ((a (reg r m)) (k (fload a)))
    (set-reg r m (wrap 32 (+ a k)))))
(defsh fmov.frm.atn (:doc "FMOV.S FRm,@Rn; FMOV DRm/XDm,@Rn") (:fpu) (fstore (reg r n)))
(defsh fmov.frm.r0n (:doc "FMOV.S FRm,@(R0,Rn); FMOV DRm/XDm,@(R0,Rn)") (:fpu)
  (fstore (wrap 32 (+ (reg r 0) (reg r n)))))
(defsh fmov.frm.pdn (:doc "FMOV.S FRm,@-Rn; FMOV DRm/XDm,@-Rn") (:fpu)
  (let ((a (wrap 32 (- (reg r n) (if (sz-p) 8 4)))))
    (fstore a)
    (set-reg r n a)))

;;; ---- the IEEE operations -----------------------------------------------------------

(defmacro define-fbinop (name op doc)
  `(defsh ,name (:doc ,doc) (:fpu)
     (if (pr-p)
         (let ((di (logand n 14)) (mi (logand m 14)))
           (let ((v (ieee-op ,op :f64 (dr di) (dr mi)))) (set-dr di v)))
         (let ((v (ieee-op ,op :f32 (reg fr n) (reg fr m)))) (set-reg fr n v)))))

(define-fbinop fadd.frm.frn fadd "FADD FRm,FRn; FADD DRm,DRn")
(define-fbinop fsub.frm.frn fsub "FSUB FRm,FRn; FSUB DRm,DRn")
(define-fbinop fmul.frm.frn fmul "FMUL FRm,FRn; FMUL DRm,DRn")
(define-fbinop fdiv.frm.frn fdiv "FDIV FRm,FRn; FDIV DRm,DRn")

(defsh fsqrt.frn (:doc "FSQRT FRn; FSQRT DRn") (:fpu)
  (if (pr-p)
      (let* ((di (logand n 14)) (v (ieee-op fsqrt :f64 (dr di)))) (set-dr di v))
      (let ((v (ieee-op fsqrt :f32 (reg fr n)))) (set-reg fr n v))))

;; FMAC FR0,FRm,FRn: FR0 * FRm rounded, then + FRn rounded, as [MAME]
;; sh4.cpp FMAC computes it *(unverified: the hardware may round once)*;
;; with PR = 1 nothing
(defsh fmac.fr0.frm.frn (:doc "FMAC FR0,FRm,FRn") (:fpu)
  (unless (pr-p)
    (let* ((p (ieee-op fmul :f32 (reg fr 0) (reg fr m)))
           (v (ieee-op fadd :f32 p (reg fr n))))
      (set-reg fr n v))))

(defsh fneg.frn (:doc "FNEG FRn; FNEG DRn: the sign inverted") (:fpu)
  (let ((i (if (pr-p) (logand n 14) n))) (set-reg fr i (logxor (reg fr i) #x80000000))))
(defsh fabs.frn (:doc "FABS FRn; FABS DRn: the sign cleared") (:fpu)
  (let ((i (if (pr-p) (logand n 14) n))) (set-reg fr i (logand (reg fr i) #x7FFFFFFF))))

;; the comparisons: T, 0 for a NaN; V for a signaling NaN (EQ) or any
;; NaN (GT) [SH4SM] 9 "FCMP" *(unverified)*
(defmacro fcmp (fmt pred a b)
  `(let ((x (if (dn-p) (fdaz ,fmt ,a) ,a)) (y (if (dn-p) (fdaz ,fmt ,b) ,b)))
     (denormal-check ,fmt x y)
     (ieee-cause ,(if (eq pred :eq)
                      `(if (or (sh-snan-p ,fmt x) (sh-snan-p ,fmt y)) +cause-v+ 0)
                      `(if (or (fnan-p ,fmt x) (fnan-p ,fmt y)) +cause-v+ 0)))
     (set-tbit ,(if (eq pred :eq) `(feq ,fmt x y) `(flt ,fmt y x)))))

(defsh fcmp-eq.frm.frn (:doc "FCMP/EQ FRm,FRn; DRm,DRn") (:fpu)
  (if (pr-p) (fcmp :f64 :eq (dr (logand n 14)) (dr (logand m 14))) (fcmp :f32 :eq (reg fr n) (reg fr m))))
(defsh fcmp-gt.frm.frn (:doc "FCMP/GT FRm,FRn: T when FRn > FRm; DRm,DRn") (:fpu)
  (if (pr-p) (fcmp :f64 :gt (dr (logand n 14)) (dr (logand m 14))) (fcmp :f32 :gt (reg fr n) (reg fr m))))

;; FLOAT FPUL,FRn: the signed FPUL rounded (exact to double)
(defsh float.fpul.frn (:doc "FLOAT FPUL,FRn; FLOAT FPUL,DRn") (:fpu)
  (let ((i (the (signed-byte 32) (sext 32 (reg fpul)))))
    (if (pr-p)
        (set-dr (logand n 14) (int-to-f :f64 :rne i))
        (let ((v (int-to-f :f32 (sh-rm) i)))
          (ieee-cause (cause-of (fflags int-to-f :f32 (sh-rm) i)))
          (set-reg fr n v)))))

;; FTRC FRm,FPUL: toward zero, saturated to the signed 32-bit range; a
;; NaN gives #x80000000 [MAME] sh4.cpp FTRC; V when out of range or NaN
(defmacro ftrc (fmt x)
  `(let ((v ,x))
     (denormal-check ,fmt v)
     (ieee-cause (if (fnan-p ,fmt v) +cause-v+ (cause-of (fflags fcvt-to-int ,fmt :rtz v -2147483648 2147483647))))
     (if (fnan-p ,fmt v) #x80000000 (wrap 32 (fcvt-to-int ,fmt :rtz v -2147483648 2147483647)))))
(defsh ftrc.frn.fpul (:doc "FTRC FRm,FPUL; FTRC DRm,FPUL") (:fpu)
  (let ((v (if (pr-p) (ftrc :f64 (dr (logand n 14))) (ftrc :f32 (reg fr n)))))
    (set-reg fpul v)))

;; FCNVDS DRm,FPUL and FCNVSD FPUL,DRn: PR = 1 only, else nothing [MAME]
(defsh fcnvds.drn.fpul (:doc "FCNVDS DRm,FPUL: the double rounded to single") (:fpu)
  (when (pr-p)
    (let* ((x0 (dr (* 2 dn))) (x (if (dn-p) (fdaz :f64 x0) x0)))
      (denormal-check :f64 x)
      (if (fnan-p :f64 x)
          (progn (ieee-cause (if (sh-snan-p :f64 x) +cause-v+ 0)) (set-reg fpul +sh-qnan32+))
          (let ((v (fcvt :f32 :f64 (sh-rm) x)))
            (ieee-cause (cause-of (fflags fcvt :f32 :f64 (sh-rm) x)))
            (set-reg fpul (if (dn-p) (fftz :f32 v) v)))))))
(defsh fcnvsd.fpul.drn (:doc "FCNVSD FPUL,DRn: the single as a double (exact)") (:fpu)
  (when (pr-p)
    (let* ((x0 (reg fpul)) (x (if (dn-p) (fdaz :f32 x0) x0)))
      (denormal-check :f32 x)
      (if (fnan-p :f32 x)
          (progn (ieee-cause (if (sh-snan-p :f32 x) +cause-v+ 0)) (set-dr (* 2 dn) +sh-qnan64+))
          (progn (ieee-cause 0) (set-dr (* 2 dn) (fcvt :f64 :f32 :rne x)))))))

;;; ---- FIPR, FTRV, FSCA, FSRRA: [MAME] sh4fpu.cpp, bit for bit -----------------------

(defconstant +fpu-round+ (ash 1 19))     ; every product register adds this before it drops its low 20 bits
(defconstant +product-scale+ 280)        ; (2 * (127 + 23)) - 20
(defconstant +fsca-kc+ #x648340)         ; the FSCA even term's constant, about 4 * pi

;; the 17 FSCA words, from sin(m * pi / 32): c0, l, e, q
(declaim (type (simple-array (unsigned-byte 32) (68)) *fsca-rom*))
(defparameter *fsca-rom*
  (make-array 68 :element-type '(unsigned-byte 32) :initial-contents
    '(0 #x000000 0 #x000   6577819 #x4ed47f 3 #x103   13092290 #x4e7352 2 #x204
      19480674 #x74bafb 2 #x300   25681450 #x4cf16d 1 #x3f5   31634899 #x5ec7aa 1 #x4df
      37283686 #x6fb43b 1 #x5be   42573411 #x7f8d66 1 #x68f   47453131 #x47160c 0 #x74f
      51875851 #x4db624 0 #x7fd   55798982 #x5396a4 0 #x898   59184735 #x58a910 0 #x91d
      62000504 #x5ce0e5 0 #x98c   64219180 #x6033bf 0 #x9e4   65819382 #x62996b 0 #xa23
      66785715 #x640c00 0 #xa49   67108863 #x6487ed 0 #xa56)))

;; the 34 FSRRA words (17 for an even exponent, then 17 for an odd one):
;; c0, rec1, e1, c2f, c3f
(declaim (type (simple-array (unsigned-byte 32) (170)) *fsrra-rom*))
(defparameter *fsrra-rom*
  (make-array 170 :element-type '(unsigned-byte 32) :initial-contents
    '(67108864 #x400000 2 12296 320   65105160 #x74dfa6 1 10566 260   63270842 #x6b454d 1 9159 212
      61583317 #x62ea16 1 8000 176    60023991 #x5b96df 1 7037 148    58577421 #x552032 1 6228 124
      57230630 #x4f6360 1 5545 106    55972662 #x4a4474 1 4962 90     54794160 #x45aca4 1 4460 78
      53687088 #x418937 1 4029 68     52644524 #x7b9555 0 3651 58     51660427 #x74c814 0 3323 52
      50729532 #x6e94e4 0 3035 46     49847212 #x68e955 0 2779 40     49009384 #x63b5b8 0 2553 36
      48212432 #x5eec9f 0 2352 32     47453132 #x5a8279 0 2174 28
      47453132 #x5a8279 1 8695 226    46036301 #x52a463 1 7471 183    44739243 #x4bda13 1 6476 151
      43545981 #x45f16b 1 5658 124    42443371 #x40c371 1 4976 104    41420491 #x7862d1 0 4404 87
      40468166 #x704598 0 3921 74     39578650 #x6907ab 0 3508 63     38745321 #x6288d1 0 3154 55
      37962507 #x5cae91 0 2847 47     37225301 #x5762f9 0 2581 41     36529438 #x5293b8 0 2350 36
      35871196 #x4e3168 0 2146 32     35247303 #x4a2f01 0 1965 28     34654868 #x468169 0 1805 25
      34091336 #x431f22 0 1664 22     33554432 #x400000 0 1537 20)))

;; the multiplier array: REC recoded (28 bits signed), MUL the
;; multiplicand (25 bits signed) [MAME] sh4fpu.cpp multiply
(defun sh4-multiply (rec mul)
  (declare (type (signed-byte 64) rec mul))
  (let ((low (logand rec #x3FFFF)))
    (declare (type (unsigned-byte 32) low))
    (if (= (logand mul #xFFFF) 0)
        ;; nothing below column 16: only the negative rows' corrections
        (let* ((neg (logand (ash low -1) (lognot (logand low (ash low 1))) #x15555))
               (carry (if (>= (popcnt 32 (logand neg #x00015)) 2) 1 0))
               (parity (logand (popcnt 32 (logand neg #x15000)) 1)))
          (the (signed-byte 64) (+ (* rec mul) (* (- (+ carry (- parity)) (popcnt 32 neg)) #x10000))))
        (let ((sum (* (- rec (sext 18 low)) mul)) (carry 0) (parity 0) (bits (ash low 1)))
          (declare (type (signed-byte 64) sum) (type (unsigned-byte 32) carry parity bits))
          (dotimes (k 9)
            (let* ((sel (logand bits 7))
                   (base (cond ((or (= sel 1) (= sel 2)) mul)
                               ((= sel 3) (* mul 2))
                               ((= sel 4) (lognot (* mul 2)))
                               ((or (= sel 5) (= sel 6)) (lognot mul))
                               (t 0)))
                   (row (* base (ash 1 (* 2 k)))))
              (declare (type (signed-byte 64) base row))
              (setq sum (+ sum (logandc2 row #xFFFF)))
              (cond ((< k 3) (setq carry (+ carry (ldb (byte 1 15) row))))
                    ((>= k 6) (setq parity (logxor parity (ldb (byte 1 16) row)))))
              (setq bits (ash bits -2))))
          (when (>= carry 2) (setq sum (+ sum #x10000)))
          (when (= parity 1) (setq sum (- sum #x10000)))
          sum))))

;; a product register feeding a multiplier
(defun sh4-latch (rec mul)
  (declare (type (signed-byte 64) rec mul))
  (the (signed-byte 64) (ash (+ (sh4-multiply rec mul) +fpu-round+) -23)))

;; a product through its aligner: cut off, a negative input gets a hot one
(defun sh4-align (rec mul shift)
  (declare (type (signed-byte 64) rec mul) (type (unsigned-byte 8) shift))
  (let ((p (+ (sh4-multiply rec mul) +fpu-round+)))
    (declare (type (signed-byte 64) p))
    (the (signed-byte 64) (+ (ash p (- shift)) (if (< p 0) 1 0)))))

;; 24 bits of VALUE whose top bit is TOP, rounded to nearest even unless
;; RZ: -> the bits, and bit 31 set when the rounding carried (TOP + 1)
(defun sh4-round-mantissa (value top rz)
  (declare (type (unsigned-byte 64) value) (type (unsigned-byte 8) top rz))
  (if (<= top 23)
      (the (unsigned-byte 32) (wrap 32 (ash value (- 23 top))))
      (let* ((shift (- top 23)) (result (ash value (- shift))))
        (declare (type (unsigned-byte 64) result))
        (if (= rz 1)
            (the (unsigned-byte 32) (wrap 32 result))
            (let ((rest (logand value (- (ash 1 shift) 1))) (half (ash 1 (- shift 1))))
              (declare (type (unsigned-byte 64) rest half))
              (when (or (> rest half) (and (= rest half) (= (logand result 1) 1)))
                (setq result (+ result 1)))
              (the (unsigned-byte 32)
                   (if (/= (ash result -24) 0)
                       (logior (wrap 32 (ash result -1)) #x80000000)
                       (wrap 32 result))))))))

;; one FIPR product (sh4fpu.cpp fipr's loop body) on the FVm element A
;; and the recoded FVn element B: updates the variables of SH4-FIPR
(defmacro fipr-term (a b p e)
  `(let* ((neg (ldb (byte 1 31) (logxor ,a ,b)))
          (fa (logand ,a #x7FFFFF)) (fb (logand ,b #x7FFFFF))
          (ea (ldb (byte 8 23) ,a)) (eb (ldb (byte 8 23) ,b))
          (za (and (= ea 0) (or (= dn 1) (= fa 0))))
          (zb (and (= eb 0) (or (= dn 1) (= fb 0)))))
     (cond
       ((or (= ea 255) (= eb 255))
        (cond ((or (and (= ea 255) (/= fa 0)) (and (= eb 255) (/= fb 0)))
               (setq nan 1)
               (when (or (and (= ea 255) (logbitp 22 fa)) (and (= eb 255) (logbitp 22 fb)))
                 (setq invalid 1)))
              ((or za zb) (setq nan 1 invalid 1))
              ((= neg 1) (setq infn (+ infn 1)))
              (t (setq infp (+ infp 1)))))
       ((or za zb) nil)
       (t
        (let ((ma (if (= ea 0) fa (logior fa #x800000))) (xa (if (= ea 0) 1 ea))
              (mb (if (= eb 0) fb (logior fb #x800000))) (xb (if (= eb 0) 1 eb)))
          (when (> (+ xa xb) 75)
            (let ((q (ash (+ (sh4-multiply mb ma) +fpu-round+) -20)))
              (declare (type (signed-byte 64) q))
              (when (/= q 0)
                (setq ,p (if (= neg 1) (- q) q) ,e (+ xa xb) greatest (max greatest (+ xa xb)))))))))))

;; a product's share of the sum: its magnitude cut to the greatest exponent
(defmacro fipr-share (p e)
  `(let ((shift (- greatest ,e)))
     (if (< shift 40) (if (< ,p 0) (- (ash (- ,p) (- shift))) (ash ,p (- shift))) 0)))

;; FIPR of FVm (A0-A3) and FVn (B0-B3, recoded) [MAME] sh4fpu.cpp fipr:
;; -> the result, and the cause in bits 37-32
(defun sh4-fipr (a0 a1 a2 a3 b0 b1 b2 b3 rz dn)
  (declare (type (unsigned-byte 32) a0 a1 a2 a3 b0 b1 b2 b3) (type (unsigned-byte 8) rz dn))
  (let ((nan 0) (invalid 0) (infp 0) (infn 0) (greatest 0)
        (p0 0) (p1 0) (p2 0) (p3 0) (e0 0) (e1 0) (e2 0) (e3 0))
    (declare (type (unsigned-byte 32) nan invalid infp infn greatest e0 e1 e2 e3)
             (type (signed-byte 64) p0 p1 p2 p3))
    (fipr-term a0 b0 p0 e0) (fipr-term a1 b1 p1 e1) (fipr-term a2 b2 p2 e2) (fipr-term a3 b3 p3 e3)
    (when (and (> infp 0) (> infn 0)) (setq nan 1 invalid 1))
    (cond
      ((= nan 1) (logior +sh-qnan32+ (ash (if (= invalid 1) +cause-v+ 0) 32)))
      ((>= (+ infp infn) 2) (logior (logand (logxor a0 b0) #x80000000) #x7F800000))
      ((> (+ infp infn) 0) (logior (if (> infn 0) #x80000000 0) #x7F800000))
      (t
       (let ((sum (+ (fipr-share p0 e0) (fipr-share p1 e1) (fipr-share p2 e2) (fipr-share p3 e3))))
         (declare (type (signed-byte 64) sum))
         (if (= sum 0)
             (ash (logior +cause-i+ +cause-u+) 32)
             (let* ((sign (if (< sum 0) #x80000000 0))
                    (mag (if (< sum 0) (- sum) sum))
                    (top (- (integer-length mag) 1))
                    (e (- (+ top greatest 127) +product-scale+)))
               (declare (type (unsigned-byte 64) mag) (type (signed-byte 32) top e))
               (if (and (< e 1) (= dn 0))
                   ;; a denormal, rounded where it ends; a carry makes the smallest normal
                   (let ((top2 (+ top (- 1 e))))
                     (logior sign (if (< top2 85) (logand (sh4-round-mantissa mag top2 rz) #xFFFFFF) 0)
                             (ash (logior +cause-i+ +cause-u+) 32)))
                   (let* ((rr (sh4-round-mantissa mag top rz))
                          (e2 (+ e (ash rr -31))))
                     (cond ((< e2 1) (logior sign (ash (logior +cause-i+ +cause-u+) 32)))
                           ((>= e2 255) (logior sign (if (= rz 1) #x7F7FFFFF #x7F800000)
                                                (ash (logior +cause-i+ +cause-o+) 32)))
                           (t (logior sign (ash e2 23) (logand rr #x7FFFFF) (ash +cause-i+ 32)))))))))))))

;; FSRRA [MAME] sh4fpu.cpp fsrra: -> the result, the cause in bits 37-32
(defun sh4-fsrra (x rz dn)
  (declare (type (unsigned-byte 32) x) (type (unsigned-byte 8) rz dn))
  (let ((negative (ldb (byte 1 31) x)) (exponent (ldb (byte 8 23) x)) (mantissa (logand x #x7FFFFF)))
    (cond
      ((= exponent 255)
       ;; NaNs do not propagate, and +infinity is not even inexact
       (logior (if (or (/= mantissa 0) (= negative 1)) +sh-qnan32+ 0)
               (ash (if (/= mantissa 0)
                        (if (logbitp 22 mantissa) +cause-v+ 0)
                        (if (= negative 1) +cause-v+ 0))
                    32)))
      ((= exponent 0)
       (cond ((or (= mantissa 0) (= dn 1))       ; -0 gives -infinity
              (logior (logand x #x80000000) #x7F800000 (ash +cause-z+ 32)))
             ((= negative 1) (logior +sh-qnan32+ (ash +cause-v+ 32)))
             (t (logior x (ash +cause-e+ 32)))))
      ((= negative 1) (logior +sh-qnan32+ (ash +cause-v+ 32)))
      (t
       ;; x = 1.m * 2^parity * 4^k
       (let* ((parity (logand (- exponent 127) 1))
              (k (floor (- exponent 127 parity) 2))
              (node (ash (+ mantissa (ash 1 18)) -19))
              (w (* 5 (+ (if (= parity 1) 17 0) node)))
              (c0 (aref *fsrra-rom* w)) (rec1 (aref *fsrra-rom* (+ w 1))) (e1 (aref *fsrra-rom* (+ w 2)))
              (c2f (aref *fsrra-rom* (+ w 3))) (c3f (aref *fsrra-rom* (+ w 4)))
              (dx (* (- mantissa (ash node 19)) 16))
              (sq (sh4-latch dx dx))
              (t1 (sh4-align rec1 dx (- 26 e1)))
              (t2 (sh4-align (ash c2f 9) sq 29))
              (t3 (sh4-align dx (sh4-latch (ash c3f 8) sq) 27))
              (value (wrap 64 (- (+ (- c0 t1) t2) t3)))
              ;; only an exact power of four gets as far as 2^26
              (top (if (logbitp 26 value) 26 25))
              (rr (sh4-round-mantissa value top rz))
              (top2 (+ top (ash rr -31))))
         (declare (type (signed-byte 32) k) (type (signed-byte 64) dx sq t1 t2 t3)
                  (type (unsigned-byte 64) value))
         (logior (wrap 32 (ash (+ (- top2 26 k) 127) 23)) (logand rr #x7FFFFF) (ash +cause-i+ 32)))))))

;; FSCA's sine of ANGLE (a 2^16 turn), on a 2^-26 grid [MAME] sh4fpu.cpp fsca
(defun sh4-fsca (angle)
  (declare (type (unsigned-byte 32) angle))
  (let* ((a (wrap 32 (+ angle 512)))
         (node (ldb (byte 6 10) a))
         (swap (ldb (byte 1 4) node))
         (m (if (= swap 1) (- 16 (logand node 15)) (logand node 15)))
         (own (* 4 m)) (other (* 4 (- 16 m)))
         (dx (* (- (logand a 1023) 512) 8192))
         (t1 (sh4-align (aref *fsca-rom* (+ other 1)) dx (+ 23 (aref *fsca-rom* (+ other 2)))))
         (t2 (sh4-align (aref *fsca-rom* (+ own 1)) (sh4-latch dx (sh4-latch +fsca-kc+ dx))
                        (+ 27 (aref *fsca-rom* (+ own 2)))))
         (t3 (sh4-align (ash (aref *fsca-rom* (+ other 3)) 5) (sh4-latch (sh4-latch dx dx) dx) 26))
         (value (- (+ (aref *fsca-rom* own) (if (= swap 1) (- t3 t1) (- t1 t3))) t2)))
    (declare (type (signed-byte 64) dx t1 t2 t3 value))
    (the (signed-byte 64) (if (= (ldb (byte 1 5) node) 1) (- value) value))))

;; the single of FSCA's VALUE: zero is +0 at both crossings
(defun sh4-fsca-round (value rz)
  (declare (type (signed-byte 64) value) (type (unsigned-byte 8) rz))
  (if (= value 0)
      0
      (let* ((mag (if (< value 0) (- value) value))
             (top (- (integer-length mag) 1))
             (rr (sh4-round-mantissa mag top rz))
             (top2 (+ top (ash rr -31))))
        (declare (type (unsigned-byte 64) mag))
        (the (unsigned-byte 32)
             (logior (if (< value 0) #x80000000 0) (wrap 32 (ash (+ (- 127 26) top2) 23)) (logand rr #x7FFFFF))))))

(defmacro rz-bit () `(if (= (reg-field fpscr rm) 1) 1 0))
(defmacro dn-bit () `(reg-field fpscr dn))

;; the result in bits 31-0 and the cause in 37-32 of a function above
(defmacro split-cause (v) `(set-cause (ldb (byte 6 32) ,v)))

(defsh fipr.fvm.fvn (:doc "FIPR FVm,FVn: the inner product into FR(4n + 3)") (:fpu)
  (unless (pr-p)
    (let* ((i (* 4 vm)) (j (* 4 vn))
           (v (sh4-fipr (reg fr i) (reg fr (+ i 1)) (reg fr (+ i 2)) (reg fr (+ i 3))
                        (reg fr j) (reg fr (+ j 1)) (reg fr (+ j 2)) (reg fr (+ j 3))
                        (rz-bit) (dn-bit))))
      (split-cause v)
      (set-reg fr (+ j 3) (ldb (byte 32 0) v)))))

;; FTRV XMTRX,FVn: four FIPRs of FVn with XMTRX's rows (the recoded
;; operand); the causes joined
(defsh ftrv.xmtrx.fvn (:doc "FTRV XMTRX,FVn") (:fpu)
  (unless (pr-p)
    (let* ((j (* 4 vn))
           (f0 (reg fr j)) (f1 (reg fr (+ j 1))) (f2 (reg fr (+ j 2))) (f3 (reg fr (+ j 3)))
           (r0 (sh4-fipr f0 f1 f2 f3 (reg xf 0) (reg xf 4) (reg xf 8) (reg xf 12) (rz-bit) (dn-bit)))
           (r1 (sh4-fipr f0 f1 f2 f3 (reg xf 1) (reg xf 5) (reg xf 9) (reg xf 13) (rz-bit) (dn-bit)))
           (r2 (sh4-fipr f0 f1 f2 f3 (reg xf 2) (reg xf 6) (reg xf 10) (reg xf 14) (rz-bit) (dn-bit)))
           (r3 (sh4-fipr f0 f1 f2 f3 (reg xf 3) (reg xf 7) (reg xf 11) (reg xf 15) (rz-bit) (dn-bit))))
      (set-cause (ldb (byte 6 32) (logior r0 r1 r2 r3)))
      (set-reg fr j (ldb (byte 32 0) r0)) (set-reg fr (+ j 1) (ldb (byte 32 0) r1))
      (set-reg fr (+ j 2) (ldb (byte 32 0) r2)) (set-reg fr (+ j 3) (ldb (byte 32 0) r3)))))

;; FSCA FPUL,DRn: the sine into FR(2n), the cosine (a quarter turn on)
;; into FR(2n + 1); always inexact
(defsh fsca.fpul.drn (:doc "FSCA FPUL,DRn") (:fpu)
  (unless (pr-p)
    (let* ((i (* 2 dn))
           (s (sh4-fsca-round (sh4-fsca (reg fpul)) (rz-bit)))
           (c (sh4-fsca-round (sh4-fsca (wrap 32 (+ (reg fpul) #x4000))) (rz-bit))))
      (set-cause +cause-i+)
      (set-reg fr i s)
      (set-reg fr (+ i 1) c))))

;; FSRRA FRn: 1 / sqrt(FRn); an FPU error leaves FRn
(defsh fsrra.frn (:doc "FSRRA FRn") (:fpu)
  (unless (pr-p)
    (let ((v (sh4-fsrra (reg fr n) (rz-bit) (dn-bit))))
      (split-cause v)
      (set-reg fr n (ldb (byte 32 0) v)))))
