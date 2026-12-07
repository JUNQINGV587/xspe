;;;; x87.lisp - the x87 FPU's rules on its values: core's IEEE primitives on :ext80 under the FCW.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The x87 computes on core's :ext80 (src/core/float.lisp, docs/float.md)
;;;; with these rules around the primitives. They are functions of values
;;;; and of the control word only: the register stack, the tags and the
;;;; status word are the description's (src/isa/i386/x87.lisp), so that the
;;;; x86-64 guest can take the same rules. [SDM] is the pinned Vol. 2; the
;;;; rules that Vol. 2 does not state are from Vol. 1, chapters 4 and 8
;;;; *(unverified: the kit pins Vol. 2 only)*, and each one is checked
;;;; against the host's own x87 (tests/isa/i386/x87diff.c, i386_x87diff).
;;;;
;;;; * FCW: the exception masks (bits 0-5: IM DM ZM OM UM PM), the
;;;;   precision control PC (bits 8-9: 00 24 bits, 10 53 bits, 11 64 bits;
;;;;   01 is reserved and computes as 64 bits *(unverified)*) and the
;;;;   rounding control RC (bits 10-11: nearest even, down, up, toward
;;;;   zero). PC applies to FADD, FSUB, FMUL, FDIV, FSQRT and their forms
;;;;   only; each other result rounds to 64 bits, a store to its format.
;;;; * The operands: an unnormal (exponent not 0, integer bit 0), a pseudo-
;;;;   infinity and a pseudo-NaN are unsupported: the invalid operation
;;;;   exception (IE). A denormal or a pseudo-denormal operand (exponent 0)
;;;;   sets DE when it takes part in a computation.
;;;; * NaNs (Vol. 1, Table 4-7): a signaling NaN operand sets IE; the result
;;;;   is the NaN operand quieted, a quiet NaN before a signaling one, and of
;;;;   two of the same kind the one of the larger significand (equal: the
;;;;   positive one *(unverified)*). An invalid operation without NaN
;;;;   operands gives the QNaN indefinite: sign 1, exponent 7FFFH,
;;;;   significand C000000000000000H.
;;;; * C1 ([SDM] FADD, FST...: "Set if result was rounded up; cleared
;;;;   otherwise"): the rounded result's magnitude is above the exact one's:
;;;;   it differs from the result rounded toward zero.
;;;; * Underflow and overflow are IEEE's with tininess after rounding (core's
;;;;   fflags :tiny :after); a masked underflow is tiny and inexact.
;;;;
;;;; A result is one integer: the value in bits 79-0 and the status bits of
;;;; the FSW it sets in bits 95-80 (IE 0, DE 1, ZE 2, OE 3, UE 4, PE 5, C1
;;;; 9), X87-VAL and X87-FLAGS.

(in-package :isa.x86)

;; the FSW's bits ([SDM] FSTSW: the status word; Vol. 1, Figure 8-4)
(defconstant +x87-ie+ 1)
(defconstant +x87-de+ 2)
(defconstant +x87-ze+ 4)
(defconstant +x87-oe+ 8)
(defconstant +x87-ue+ 16)
(defconstant +x87-pe+ 32)
(defconstant +x87-sf+ 64)
(defconstant +x87-es+ 128)
(defconstant +x87-c0+ #x100)
(defconstant +x87-c1+ #x200)
(defconstant +x87-c2+ #x400)
(defconstant +x87-c3+ #x4000)
(defconstant +x87-b+ #x8000)

;; the QNaN indefinite of the formats: :ext80, the 64-bit and 32-bit floats
(defconstant +x87-indefinite+ #xFFFFC000000000000000)
(defconstant +x87-indefinite64+ #xFFF8000000000000)
(defconstant +x87-indefinite32+ #xFFC00000)

(defmacro x87-val (r) `(ldb (byte 80 0) ,r))
(defmacro x87-flags (r) `(ldb (byte 16 80) ,r))
(defmacro x87-pack (v f) `(logior (ldb (byte 80 0) ,v) (ash (ldb (byte 16 0) ,f) 80)))

(defmacro x87-rm (fcw)
  "the FCW's RC as the kit's rounding mode"
  `(x86-rc-code (bit-field ,fcw 10 2)))

;;; ---- the classes of a value --------------------------------------------------------------

(defmacro x87-exp (x) `(bit-field ,x 64 15))
(defmacro x87-j (x) `(bit-at ,x 63))

(defun x87-unsupported-p (x)
  "an unnormal, a pseudo-infinity or a pseudo-NaN: an exponent not 0 with the integer bit 0"
  (declare (type (unsigned-byte 80) x))
  (and (/= (x87-exp x) 0) (= (x87-j x) 0)))

(defun x87-denormal-p (x)
  "a denormal or a pseudo-denormal: exponent 0, a significand not 0"
  (declare (type (unsigned-byte 80) x))
  (and (= (x87-exp x) 0) (/= (bit-field x 0 64) 0)))

(defun x87-lead-exp (x)
  "the exponent of the leading bit of the finite nonzero X"
  (declare (type (unsigned-byte 80) x))
  (+ (funit-exp :ext80 x) (integer-length (fsig :ext80 x)) -1))

(defun x87-nan-p (x)
  (declare (type (unsigned-byte 80) x))
  (and (= (x87-exp x) #x7FFF) (= (x87-j x) 1) (/= (bit-field x 0 63) 0)))

(defun x87-snan-p (x)
  (declare (type (unsigned-byte 80) x))
  (and (x87-nan-p x) (= (bit-at x 62) 0)))

(defun x87-quiet (x)
  (declare (type (unsigned-byte 80) x))
  (logior x (ash 1 62)))

(defun x87-tag (x)
  "the tag of a register holding X ([SDM] FSTENV; Vol. 1, 8.1.7): 0 valid, 1 zero, 2 special (a NaN,
   an infinity, a denormal, an unsupported value)"
  (declare (type (unsigned-byte 80) x))
  (cond ((or (= (x87-exp x) #x7FFF) (x87-unsupported-p x) (x87-denormal-p x)) 2)
        ((= (bit-field x 0 64) 0) 1)
        (t 0)))

(defun x87-class (x)
  "FXAM's C3, C2, C0 of a register holding X ([SDM] FXAM, Operation): 000 unsupported, 001 NaN,
   010 normal, 011 infinity, 100 zero, 110 denormal (101, empty, is the caller's)"
  (declare (type (unsigned-byte 80) x))
  (cond ((x87-unsupported-p x) 0)
        ((x87-nan-p x) 1)
        ((= (x87-exp x) #x7FFF) 3)
        ((= (bit-field x 0 64) 0) 4)
        ((= (x87-exp x) 0) 6)
        (t 2)))

;;; ---- NaNs --------------------------------------------------------------------------------

(defun x87-nan2 (a b)
  "the NaN result of an operation on A and B, one of them a NaN (Vol. 1, Table 4-7), with IE for a
   signaling one"
  (declare (type (unsigned-byte 80) a b))
  (let ((f (if (or (x87-snan-p a) (x87-snan-p b)) +x87-ie+ 0))
        (qa (x87-quiet a)) (qb (x87-quiet b)))
    (x87-pack
     (cond ((not (x87-nan-p b)) qa)
           ((not (x87-nan-p a)) qb)
           ;; a quiet NaN before a signaling one
           ((and (x87-snan-p a) (not (x87-snan-p b))) qb)
           ((and (x87-snan-p b) (not (x87-snan-p a))) qa)
           ;; the larger significand; equal, the positive one
           ((> (bit-field qa 0 64) (bit-field qb 0 64)) qa)
           ((< (bit-field qa 0 64) (bit-field qb 0 64)) qb)
           ((= (bit-at qa 79) 0) qa)
           (t qb))
     f)))

;;; ---- the IEEE operations -----------------------------------------------------------------

(defun x87-core-flags (f)
  "core's IEEE flags (invalid 1, divide-by-zero 2, overflow 4, underflow 8, inexact 16) as the FSW's"
  (logior (logand f 1) (ash (logand f 30) 1)))

;; FMT bound in BODY to the format of FCW's precision control
(defmacro x87-with-pc ((fmt fcw) &body body)
  `(case (bit-field ,fcw 8 2)
     (0 ,(subst :ext80/p24 fmt `(progn ,@body)))
     (2 ,(subst :ext80/p53 fmt `(progn ,@body)))
     (t ,(subst :ext80 fmt `(progn ,@body)))))

;; the result of the primitive call CALL with its flags, C1 (CALL's result differs from RTZ, the same call
;; toward zero) and for an invalid operation INDEFINITE
(defmacro x87-rounded (call rtz &optional (indefinite '+x87-indefinite+))
  `(let* ((r ,call)
          (f (x87-core-flags (fflags ,@call :tiny :after))))
     (if (/= (logand f +x87-ie+) 0)
         (x87-pack ,indefinite f)
         (x87-pack r (logior f (if (and (/= (logand f +x87-pe+) 0) (/= r ,rtz)) +x87-c1+ 0))))))

(defun x87-arith-rounded (op fcw a b)
  "A op B rounded as the FCW says, with its flags (no operand a NaN or unsupported)"
  (declare (type u8 op) (type u16 fcw) (type (unsigned-byte 80) a b))
  (let ((rm (x87-rm fcw)))
    (x87-with-pc (fmt fcw)
      (case op
        (0 (x87-rounded (fadd fmt rm a b) (fadd fmt :rtz a b)))
        (1 (x87-rounded (fsub fmt rm a b) (fsub fmt :rtz a b)))
        (2 (x87-rounded (fmul fmt rm a b) (fmul fmt :rtz a b)))
        (3 (x87-rounded (fdiv fmt rm a b) (fdiv fmt :rtz a b)))
        (t (x87-rounded (fsqrt fmt rm a) (fsqrt fmt :rtz a)))))))

;; the bias adjustment of an unmasked overflow or underflow ([SDM] Vol. 1, 8.5.4 and 8.5.5): the
;; result's exponent less or more 24576
(defconstant +x87-bias-adjust+ 24576)

(defun x87-scale-exact (x k)
  "the finite X times 2^K, X and the product in range (exact); a product under the denormals, which
   only an overflowing sum can ask for, is the least denormal of X's sign (it is a sticky bit there)"
  (declare (type (unsigned-byte 80) x) (type (signed-byte 32) k))
  (cond ((fzero-p :ext80 x) x)
        ((< (+ (x87-lead-exp x) k) -16445) (logior (ash (bit-at x 79) 79) 1))
        (t (fround-parts :ext80 :rne (bit-at x 79) (+ (funit-exp :ext80 x) k) (fsig :ext80 x)))))

(defun x87-adjusted (op fcw a b up)
  "A op B with the bias adjustment, its exponent more (UP 1, an underflow) or less (UP 0, an overflow)
   by 24576: the operands scaled so that the exact result is the adjusted one and in range (a sum's
   two by 2^(+-24576), a product's by 2^(+-12288) each, a quotient's A by 2^(+-12288) and B by
   2^(-+12288)), then rounded as the FCW says, with UE or OE"
  (declare (type u8 op) (type u16 fcw) (type (unsigned-byte 80) a b) (type u1 up))
  (let* ((k (if (= up 1) +x87-bias-adjust+ (- +x87-bias-adjust+))) (h (floor k 2))
         (r (case op
              ((0 1) (x87-arith-rounded op fcw (x87-scale-exact a k) (x87-scale-exact b k)))
              (2 (x87-arith-rounded op fcw (x87-scale-exact a h) (x87-scale-exact b h)))
              (t (x87-arith-rounded op fcw (x87-scale-exact a h) (x87-scale-exact b (- h)))))))
    (x87-pack (x87-val r) (logior (logand (x87-flags r) (lognot (logior +x87-oe+ +x87-ue+)))
                                  (if (= up 1) +x87-ue+ +x87-oe+)))))

(defun x87-arith (op fcw a b)
  "A op B (OP 0 +, 1 -, 2 *, 3 /, 4 the square root of A) under the FCW's precision and rounding
   control: the result and its flags ([SDM] FADD, FSUB, FMUL, FDIV, FSQRT: their Operation, results
   tables and exceptions); an unmasked overflow or underflow (a tiny result, exact or not) gives the
   bias-adjusted result"
  (declare (type u8 op) (type u16 fcw) (type (unsigned-byte 80) a b))
  (let ((two (/= op 4)))
    (cond ((or (x87-unsupported-p a) (and two (x87-unsupported-p b)))
           (x87-pack +x87-indefinite+ +x87-ie+))
          ((or (x87-nan-p a) (and two (x87-nan-p b)))
           (x87-nan2 a (if two b a)))
          (t
           (let* ((de (if (or (x87-denormal-p a) (and two (x87-denormal-p b))) +x87-de+ 0))
                  (r (x87-arith-rounded op fcw a b))
                  (f (x87-flags r)))
             (cond
               ((or (= op 4) (/= (logand f (logior +x87-ie+ +x87-ze+)) 0)
                    (finf-p :ext80 a) (finf-p :ext80 b)))
               ((and (/= (logand f +x87-oe+) 0) (= (bit-at fcw 3) 0))
                (setq r (x87-adjusted op fcw a b 0)))
               ((and (= (bit-at fcw 4) 0) (<= (x87-exp (x87-val r)) 1))
                ;; tiny: the adjusted result under 2^(-16382 + 24576), not zero
                (let ((u (x87-adjusted op fcw a b 1)))
                  (when (and (not (fzero-p :ext80 (x87-val u)))
                             (< (x87-exp (x87-val u)) (+ 1 +x87-bias-adjust+)))
                    (setq r u)))))
             ;; a division by zero does not report a denormal dividend (the host's x87)
             (x87-pack (x87-val r) (logior (x87-flags r) (if (/= (logand f +x87-ze+) 0) 0 de))))))))

(defun x87-round-int (fcw a)
  "A rounded to an integer in the FCW's rounding control, 64 bits (FRNDINT)"
  (declare (type u16 fcw) (type (unsigned-byte 80) a))
  (let ((rm (x87-rm fcw)))
    (cond ((x87-unsupported-p a) (x87-pack +x87-indefinite+ +x87-ie+))
          ((x87-nan-p a) (x87-nan2 a a))
          (t (let ((r (x87-rounded (fround-int :ext80 rm a) (fround-int :ext80 :rtz a))))
               (x87-pack (x87-val r) (logior (x87-flags r) (if (x87-denormal-p a) +x87-de+ 0))))))))

;;; ---- conversions -------------------------------------------------------------------------

(defun x87-from-f32 (s)
  "the 32-bit float S as :ext80, exact (FLD m32fp, the arithmetic's m32fp source): a NaN keeps its
   kind (the operation takes a signaling one's QNaN or the other operand, Vol. 1 Table 4-7; FLD quiets
   it, X87-PUSH) and a signaling one sets IE, a denormal sets DE"
  (declare (type u32 s))
  (cond ((fnan-p :f32 s)
         (x87-pack (logior (ash (bit-at s 31) 79) (ash #x7FFF 64) (ash (logior 2 (bit-at s 22)) 62) (ash (bit-field s 0 22) 40))
                   (if (fsnan-p :f32 s) +x87-ie+ 0)))
        (t (x87-pack (fcvt :ext80 :f32 :rne s) (if (fsubnormal-p :f32 s) +x87-de+ 0)))))

(defun x87-from-f64 (d)
  "the 64-bit float D as :ext80, exact (as X87-FROM-F32)"
  (declare (type u64 d))
  (cond ((fnan-p :f64 d)
         (x87-pack (logior (ash (bit-at d 63) 79) (ash #x7FFF 64) (ash (logior 2 (bit-at d 51)) 62) (ash (bit-field d 0 51) 11))
                   (if (fsnan-p :f64 d) +x87-ie+ 0)))
        (t (x87-pack (fcvt :ext80 :f64 :rne d) (if (fsubnormal-p :f64 d) +x87-de+ 0)))))

(defun x87-from-int (i)
  "the signed integer I as :ext80, exact (FILD)"
  (declare (type (signed-byte 64) i))
  (int-to-f :ext80 :rne i))

(defun x87-to-f32 (fcw x)
  "X rounded to a 32-bit float in the FCW's rounding control (FST m32fp): the bits and the flags; a
   NaN keeps its sign and the high bits of its significand, quieted"
  (declare (type u16 fcw) (type (unsigned-byte 80) x))
  (let ((rm (x87-rm fcw)))
    (cond ((x87-unsupported-p x) (x87-pack +x87-indefinite32+ +x87-ie+))
          ((x87-nan-p x)
           (x87-pack (logior (ash (bit-at x 79) 31) #x7FC00000 (bit-field x 40 22))
                     (if (x87-snan-p x) +x87-ie+ 0)))
          (t (x87-rounded (fcvt :f32 :ext80 rm x) (fcvt :f32 :ext80 :rtz x) +x87-indefinite32+)))))

(defun x87-to-f64 (fcw x)
  "X rounded to a 64-bit float (FST m64fp), as X87-TO-F32"
  (declare (type u16 fcw) (type (unsigned-byte 80) x))
  (let ((rm (x87-rm fcw)))
    (cond ((x87-unsupported-p x) (x87-pack +x87-indefinite64+ +x87-ie+))
          ((x87-nan-p x)
           (x87-pack (logior (ash (bit-at x 79) 63) #x7FF8000000000000 (bit-field x 11 51))
                     (if (x87-snan-p x) +x87-ie+ 0)))
          (t (x87-rounded (fcvt :f64 :ext80 rm x) (fcvt :f64 :ext80 :rtz x) +x87-indefinite64+)))))

(defmacro x87-to-int-of (w rm x)
  `(let ((r (fcvt-to-int :ext80 ,rm ,x ,(- (ash 1 (- w 1))) ,(- (ash 1 (- w 1)) 1)))
         (f (x87-core-flags (fflags fcvt-to-int :ext80 ,rm ,x ,(- (ash 1 (- w 1))) ,(- (ash 1 (- w 1)) 1)))))
     (if (/= (logand f +x87-ie+) 0)
         (x87-pack ,(ash 1 (- w 1)) +x87-ie+)
         (x87-pack (wrap ,w r)
                   (logior f (if (/= r (fcvt-to-int :ext80 :rtz ,x ,(- (ash 1 (- w 1))) ,(- (ash 1 (- w 1)) 1)))
                                 +x87-c1+ 0))))))

(defun x87-to-int (w trunc fcw x)
  "X rounded to a signed W-bit integer (16, 32, 64) in the FCW's rounding control, or toward zero
   with TRUNC 1 (FIST, FISTP, FISTTP): its bits and flags; a NaN, an infinity or a value out of range
   is IE and the integer indefinite, 1 in the sign bit only ([SDM] FIST/FISTP, Table 3-30)"
  (declare (type u8 w trunc) (type u16 fcw) (type (unsigned-byte 80) x))
  (let ((rm (if (= trunc 1) 2 (x87-rm fcw))))
    (cond ((or (x87-unsupported-p x) (x87-nan-p x) (= (x87-exp x) #x7FFF))
           (x87-pack (ash 1 (- w 1)) +x87-ie+))
          (t (case w
               (16 (x87-to-int-of 16 rm x))
               (32 (x87-to-int-of 32 rm x))
               (t (x87-to-int-of 64 rm x)))))))

;;; ---- packed BCD (FBLD, FBSTP) --------------------------------------------------------------

;; the packed BCD integer indefinite: FFFFH, C000000000000000H ([SDM] FBSTP, Table 3-21)
(defconstant +x87-bcd-indefinite+ #xFFFFC000000000000000)

(defun x87-from-bcd (v)
  "the packed BCD V (18 digits in bits 71-0, the low digit first; the sign bit 79) as :ext80, exact
   ([SDM] FBLD: a digit outside 0-9 gives an undefined result; here its value)"
  (declare (type (unsigned-byte 80) v))
  (let ((n 0))
    (declare (type u64 n))
    (dotimes (k 18) (setq n (+ (* n 10) (bit-field v (* 4 (- 17 k)) 4))))
    (logior (ash (bit-at v 79) 79) (int-to-f :ext80 :rne n))))

(defun x87-to-bcd (fcw x)
  "X rounded to an integer in the FCW's rounding control as packed BCD (FBSTP): its bits and flags; a
   NaN, an infinity, an unsupported value or a result of more than 18 digits is IE and the BCD
   indefinite; the sign is X's ([SDM] FBSTP, Table 3-21)"
  (declare (type u16 fcw) (type (unsigned-byte 80) x))
  (let ((rm (x87-rm fcw)))
    (if (or (x87-unsupported-p x) (= (x87-exp x) #x7FFF))
        (x87-pack +x87-bcd-indefinite+ +x87-ie+)
        (let ((r (fcvt-to-int :ext80 rm x -999999999999999999 999999999999999999))
              (f (x87-core-flags (fflags fcvt-to-int :ext80 rm x -999999999999999999 999999999999999999))))
          (declare (type (signed-byte 64) r))
          (if (/= (logand f +x87-ie+) 0)
              (x87-pack +x87-bcd-indefinite+ +x87-ie+)
              (let ((a (abs r)) (out 0))
                (declare (type u64 a) (type (unsigned-byte 80) out))
                (dotimes (k 18)
                  (setq out (logior out (ash (mod a 10) (* 4 k))) a (floor a 10)))
                (x87-pack (logior out (ash (bit-at x 79) 79))
                          (logior f (if (/= r (fcvt-to-int :ext80 :rtz x -999999999999999999 999999999999999999))
                                        +x87-c1+ 0)))))))))

;;; ---- comparisons -------------------------------------------------------------------------

(defun x87-compare (quiet a b)
  "A compared with B: 0 A > B, 1 A < B, 2 equal, 3 unordered, in bits 1-0, and the flags in bits
   95-80 as a result's: IE for an unsupported operand, a signaling NaN, or with QUIET 0 any NaN
   ([SDM] FCOM, FUCOM, FCOMI: their results tables); DE for a denormal"
  (declare (type u1 quiet) (type (unsigned-byte 80) a b))
  (cond ((or (x87-unsupported-p a) (x87-unsupported-p b)) (x87-pack 3 +x87-ie+))
        ((or (x87-nan-p a) (x87-nan-p b))
         (x87-pack 3 (if (or (= quiet 0) (x87-snan-p a) (x87-snan-p b)) +x87-ie+ 0)))
        (t (x87-pack (cond ((= (feq :ext80 a b) 1) 2) ((= (flt :ext80 a b) 1) 1) (t 0))
                     (if (or (x87-denormal-p a) (x87-denormal-p b)) +x87-de+ 0)))))

;;; ---- scale, extract, remainder -----------------------------------------------------------

(defun x87-scale (fcw a b)
  "FSCALE: A * 2^RoundTowardZero(B), rounded to 64 bits in RC ([SDM] FSCALE, Operation and Table 3-36)"
  (declare (type u16 fcw) (type (unsigned-byte 80) a b))
  (let ((rm (x87-rm fcw)) (sa (bit-at a 79)) (sb (bit-at b 79))
        (de (if (or (x87-denormal-p a) (x87-denormal-p b)) +x87-de+ 0)))
    (cond ((or (x87-unsupported-p a) (x87-unsupported-p b)) (x87-pack +x87-indefinite+ +x87-ie+))
          ((or (x87-nan-p a) (x87-nan-p b)) (x87-nan2 a b))
          ((finf-p :ext80 b)
           (cond ((= sb 0) (if (fzero-p :ext80 a) (x87-pack +x87-indefinite+ +x87-ie+)
                               (x87-pack (finfinity :ext80 sa) (logand de +x87-de+))))
                 (t (if (finf-p :ext80 a) (x87-pack +x87-indefinite+ +x87-ie+)
                        (x87-pack (ash sa 79) (logand de +x87-de+))))))
          ((or (finf-p :ext80 a) (fzero-p :ext80 a)) (x87-pack a de))
          (t
           ;; the scale truncated, bounded: past 2^20 every result overflows or underflows alike; an
           ;; unmasked overflow or underflow gives the result with the bias adjustment (as X87-ARITH)
           (let* ((n (fcvt-to-int :ext80 :rtz b -1048576 1048576))
                  (r (x87-scaled fcw a n))
                  (f (x87-flags r)))
             (cond ((and (/= (logand f +x87-oe+) 0) (= (bit-at fcw 3) 0))
                    (setq r (x87-scaled-adjusted fcw a (- n +x87-bias-adjust+) +x87-oe+)))
                   ((and (= (bit-at fcw 4) 0) (< (+ (x87-lead-exp a) n) -16382))
                    (setq r (x87-scaled-adjusted fcw a (+ n +x87-bias-adjust+) +x87-ue+))))
             (x87-pack (x87-val r) (logior (x87-flags r) de)))))))

(defun x87-scaled (fcw a n)
  "the finite nonzero A times 2^N rounded to 64 bits in RC, its flags"
  (declare (type u16 fcw) (type (unsigned-byte 80) a) (type (signed-byte 32) n))
  (let ((rm (x87-rm fcw)) (sa (bit-at a 79)))
    (x87-rounded (fround-parts :ext80 rm sa (+ (funit-exp :ext80 a) n) (fsig :ext80 a))
                 (fround-parts :ext80 :rtz sa (+ (funit-exp :ext80 a) n) (fsig :ext80 a)))))

(defun x87-scaled-adjusted (fcw a n e)
  "X87-SCALED with the exception E (OE or UE) in place of the overflow and underflow it finds"
  (declare (type u16 fcw) (type (unsigned-byte 80) a) (type (signed-byte 32) n) (type u16 e))
  (let ((r (x87-scaled fcw a n)))
    (x87-pack (x87-val r) (logior (logand (x87-flags r) (lognot (logior +x87-oe+ +x87-ue+))) e))))

(defun x87-xtract (part a)
  "FXTRACT's significand (PART 0: the value with exponent 0, its sign) or exponent (PART 1: the
   unbiased exponent as a value) of A, with the flags: a zero's exponent is -infinity with ZE ([SDM]
   FXTRACT, Operation and Description)"
  (declare (type u1 part) (type (unsigned-byte 80) a))
  (cond ((x87-unsupported-p a) (x87-pack +x87-indefinite+ +x87-ie+))
        ((x87-nan-p a) (x87-nan2 a a))
        ((finf-p :ext80 a) (x87-pack (if (= part 0) a (finfinity :ext80 0)) 0))
        ((fzero-p :ext80 a) (x87-pack (if (= part 0) a (finfinity :ext80 1)) +x87-ze+))
        (t (let ((de (if (x87-denormal-p a) +x87-de+ 0)))
             (if (= part 0)
                 (x87-pack (fround-parts :ext80 :rne (bit-at a 79) (- 1 (integer-length (fsig :ext80 a)))
                                         (fsig :ext80 a))
                           de)
                 (x87-pack (int-to-f :ext80 :rne (x87-lead-exp a)) de))))))

;; N of FPREM's and FPREM1's partial remainder ([SDM] FPREM: "N := an implementation-dependent number
;; between 32 and 63") is 32 + (D mod 32), D the exponents' difference: the host's x87 (i386_x87diff)

(defun x87-rem (near a b)
  "FPREM (NEAR 0: the quotient truncated) or FPREM1 (NEAR 1: rounded to nearest even) of A by B, exact:
   the value, its flags, and C2 (incomplete), or C0 C3 C1 the quotient's bits 2, 1, 0 ([SDM] FPREM,
   FPREM1: Operation and results tables)"
  (declare (type u1 near) (type (unsigned-byte 80) a b))
  (let ((de (if (or (x87-denormal-p a) (x87-denormal-p b)) +x87-de+ 0)) (sa (bit-at a 79)))
    (cond ((or (x87-unsupported-p a) (x87-unsupported-p b)) (x87-pack +x87-indefinite+ +x87-ie+))
          ((or (x87-nan-p a) (x87-nan-p b)) (x87-nan2 a b))
          ((or (finf-p :ext80 a) (fzero-p :ext80 b)) (x87-pack +x87-indefinite+ +x87-ie+))
          ((fzero-p :ext80 a) (x87-pack a de))
          ;; a pseudo-denormal A comes back normalized (the host's x87)
          ((finf-p :ext80 b) (x87-pack (fround-parts :ext80 :rne sa (funit-exp :ext80 a) (fsig :ext80 a)) de))
          (t
           ;; the significands normalized to 64 bits, their units' exponents
           (let* ((la (integer-length (fsig :ext80 a))) (lb (integer-length (fsig :ext80 b)))
                  (ma (the u64 (ash (fsig :ext80 a) (- 64 la)))) (mb (the u64 (ash (fsig :ext80 b) (- 64 lb))))
                  (ea (- (funit-exp :ext80 a) (- 64 la))) (eb (- (funit-exp :ext80 b) (- 64 lb)))
                  (d (- ea eb)))
             (cond
               ;; |A| < |B| / 2: the quotient is 0 rounded either way, A the remainder
               ((< d -1) (x87-pack (fround-parts :ext80 :rne sa (funit-exp :ext80 a) (fsig :ext80 a)) de))
               ((< d 64)
                 ;; complete: A and B in units of the smaller unit (A at most 127 bits there)
                 (let* ((e0 (min ea eb))
                        (aa (the (unsigned-byte 128) (ash ma (- ea e0))))
                        (bb (the (unsigned-byte 128) (ash mb (- eb e0))))
                        (q (if (< d 0) 0 (floor aa bb)))
                        (r (- aa (* q bb)))
                        (neg 0))
                   (declare (type (unsigned-byte 128) q r) (type u1 neg))
                   (when (and (= near 1) (or (> (* 2 r) bb) (and (= (* 2 r) bb) (oddp q))))
                     (setq q (+ q 1) r (- bb r) neg 1))
                   (x87-pack (if (= r 0)
                                 (ash sa 79)
                                 (fround-parts :ext80 :rne (logxor sa neg) e0 r))
                             (logior de (* (bit-at q 2) +x87-c0+) (* (bit-at q 1) +x87-c3+)
                                     (* (bit-at q 0) +x87-c1+)))))
               (t
                 ;; partial: QQ := the quotient / 2^(D - N), chopped; A - B * QQ * 2^(D - N) is
                 ;; (MA * 2^N - QQ * MB) in units of 2^(EA - N)
                 (let* ((n (+ 32 (mod d 32)))
                        (aa (the (unsigned-byte 128) (ash ma n)))
                        (qq (floor aa mb))
                        (r (- aa (* qq mb))))
                   (declare (type (unsigned-byte 128) qq r))
                   (x87-pack (if (= r 0) (ash sa 79) (fround-parts :ext80 :rne sa (- ea n) r))
                             (logior de +x87-c2+))))))))))

;;; ---- the transcendental instructions -----------------------------------------------------
;;;
;;; FSIN, FCOS, FSINCOS, FPTAN, FPATAN, F2XM1, FYL2X and FYL2XP1 ([SDM]: their Operation, results tables
;;; and exceptions). The pages give each result only as an approximation; Vol. 1's bound is less than
;;; 1 ulp to nearest *(unverified: the kit pins Vol. 2)*. The function is computed in :ext144 (core's
;;; fwide.lisp, to about 2^-120) and rounded once to 64 bits in RC: the result an exact computation
;;; would give, within that bound. The precision control does not apply ([X87HOST]: every PC gives the
;;; same, as for each instruction but FADD, FSUB, FMUL, FDIV, FSQRT). What an Intel core does where the
;;; pages are silent ([X87HOST]), taken as the Pentium III's *(unverified: only a console can say)*:
;;; * the trigonometric operand is reduced by multiples of pi/2 with the 66-bit Pi of the constants
;;;   (C90FDAA22168C234CH * 2^-66, X87-CONSTANT's): the remainder exact, then the functions of it with
;;;   pi exact, so a result near a zero of the function carries the error the pages warn about;
;;; * every result the instructions compute is inexact (PE), also one that is exact (log2 8 = 3); a
;;;   special result (a zero, an infinity, FYL2X's log2 1) is not;
;;; * F2XM1 of a finite |x| > 1 ("undefined") gives x, PE; FYL2XP1 of x <= -1 gives x, PE, and of any
;;;   other x out of its range y log2(1 + x).
;;; A result is the same integer as an arithmetic one (value, flags); C2 (bit 10 of the flags) is the
;;; trigonometric operand out of range (|x| >= 2^63), whose result is the operand.

;; the 66-bit Pi as an integer: Pi = +x87-pi66+ * 2^-66, pi/2 = +x87-pi66+ * 2^-67
(defconstant +x87-pi66+ #xC90FDAA22168C234C)

(defun x87-wide (x)
  "the finite :ext80 X as :ext144, exact"
  (declare (type (unsigned-byte 80) x))
  (fcvt :ext144 :ext80 :rne x))

(defun x87-from-parts (fcw s e sig)
  "the value (-1)^S SIG 2^E (SIG > 0, of at least 66 bits: rounded to odd at 128 bits, or exact)
   rounded once to :ext80 in the FCW's RC: the result, PE (every computed result), UE for a tiny one
   (a denormal or a zero result, inexact as every one), C1 when rounded up; an unmasked overflow or
   underflow gives the result with the bias adjustment (as X87-ARITH)"
  (declare (type u16 fcw) (type u1 s) (type (signed-byte 32) e) (type (unsigned-byte 256) sig))
  (let* ((rm (x87-rm fcw))
         (r (x87-rounded (fround-parts :ext80 rm s e sig) (fround-parts :ext80 :rtz s e sig)))
         (f (x87-flags r))
         (tiny (= (x87-exp (x87-val r)) 0)))
    (cond ((and (/= (logand f +x87-oe+) 0) (= (bit-at fcw 3) 0))
           (let ((u (x87-rounded (fround-parts :ext80 rm s (- e +x87-bias-adjust+) sig)
                                 (fround-parts :ext80 :rtz s (- e +x87-bias-adjust+) sig))))
             (setq r u f (logior (logand (x87-flags u) +x87-c1+) +x87-oe+))))
          ((and tiny (= (bit-at fcw 4) 0))
           (let ((u (x87-rounded (fround-parts :ext80 rm s (+ e +x87-bias-adjust+) sig)
                                 (fround-parts :ext80 :rtz s (+ e +x87-bias-adjust+) sig))))
             (setq r u f (logior (logand (x87-flags u) +x87-c1+) +x87-ue+))))
          (tiny (setq f (logior f +x87-ue+))))
    (x87-pack (x87-val r) (logior f +x87-pe+))))

(defun x87-from-wide (fcw v)
  "the :ext144 value V (rounded to odd, not zero) rounded once, as X87-FROM-PARTS"
  (declare (type u16 fcw) (type wide v))
  (x87-from-parts fcw (fsign :ext144 v) (funit-exp :ext144 v) (fsig :ext144 v)))

(defun x87-wide-const (fcw v sign)
  "the :ext144 constant V (an angle: pi, pi/2...) with the sign SIGN, rounded as a computed result"
  (declare (type u16 fcw) (type wide v) (type u1 sign))
  (x87-from-wide fcw (logior v (ash (wrap 256 sign) 143))))

(defun x87-reduce (x)
  "the finite X, |X| < 2^63, as R + k pi/2 with the 66-bit Pi ([SDM] FSIN: \"the finite approximation of
   pi used internally for argument reduction\"): R = |X| - k Pi/2 exact, k the nearest integer to
   |X| / (Pi/2) (no tie: an odd multiple of Pi/4 has 66 significant bits); R as :ext144 in bits 143-0,
   k mod 4 in bits 145-144"
  (declare (type (unsigned-byte 80) x))
  (if (= (flt :ext80 (fabs :ext80 x) #x3FFEC90FDAA22168C235) 1)
      ;; |X| < Pi/4: X itself, k 0 (the bound: Pi/4 rounded up to 64 bits)
      (x87-wide (fabs :ext80 x))
      (let* ((sig (fsig :ext80 x)) (ue (funit-exp :ext80 x))
             ;; |X| 2^67, an integer: |X| >= Pi/4 has its unit's exponent above -67
             (n (the (unsigned-byte 256) (ash sig (+ ue 67))))
             (k (floor (+ (* 2 n) +x87-pi66+) (* 2 +x87-pi66+)))
             (kp (* (wrap 256 k) +x87-pi66+))
             ;; R's sign and magnitude (below 2^67)
             (neg (< n kp))
             (rr (if neg (- kp n) (- n kp))))
        (declare (type (unsigned-byte 64) k))
        (the (unsigned-byte 146)
             (logior (ash (wrap 256 (wrap 2 k)) 144)
                     (fround-parts :ext144 :rne (b2i neg) -67 rr))))))

(defun x87-trig-value (op x)
  "sin (OP 0), cos (1) or tan (2) of the finite nonzero X, |X| < 2^63, in :ext144 rounded to odd"
  (declare (type u8 op) (type (unsigned-byte 80) x))
  (let* ((red (x87-reduce x)) (r (wrap 144 red)) (q (bit-field red 144 2)) (sx (bit-at x 79))
         ;; the function of |X| from R by its quadrant, then of X by its parity
         (v (case op
              (0 (case q (0 (wide-sin r)) (1 (wide-cos r)) (2 (fneg :ext144 (wide-sin r))) (t (fneg :ext144 (wide-cos r)))))
              (1 (case q (0 (wide-cos r)) (1 (fneg :ext144 (wide-sin r))) (2 (fneg :ext144 (wide-cos r))) (t (wide-sin r))))
              (t (if (= (bit-at q 0) 0) (wide-tan r) (fneg :ext144 (wide-cot r)))))))
    (if (and (= sx 1) (/= op 1)) (fneg :ext144 v) v)))

(defun x87-trig (op fcw x)
  "FSIN (OP 0), FCOS (1), FPTAN's tangent (2) of X under the FCW: the result and its flags ([SDM] FSIN,
   FCOS, FPTAN: results tables); X itself and C2 for |X| >= 2^63"
  (declare (type u8 op) (type u16 fcw) (type (unsigned-byte 80) x))
  (cond ((or (x87-unsupported-p x) (finf-p :ext80 x)) (x87-pack +x87-indefinite+ +x87-ie+))
        ((x87-nan-p x) (x87-nan2 x x))
        ((fzero-p :ext80 x) (x87-pack (if (= op 1) #x3FFF8000000000000000 x) 0))
        ((>= (x87-lead-exp x) 63) (x87-pack x +x87-c2+))
        (t (let ((r (x87-from-wide fcw (x87-trig-value op x))))
             (x87-pack (x87-val r) (logior (x87-flags r) (if (x87-denormal-p x) +x87-de+ 0)))))))

(defun x87-atan-special (fcw y x)
  "FPATAN of a zero or an infinity Y or X, neither a NaN ([SDM] FPATAN, Table 3-32: the angle of the
   point (X, Y) in the limit, as C's atan2)"
  (declare (type u16 fcw) (type (unsigned-byte 80) y x))
  (let ((sy (bit-at y 79)) (sx (bit-at x 79)))
    (cond ((fzero-p :ext80 y)
           (if (= sx 0) (x87-pack (ash sy 79) 0) (x87-wide-const fcw +wide-pi+ sy)))
          ((finf-p :ext80 y)
           (cond ((not (finf-p :ext80 x)) (x87-wide-const fcw (wide-scale +wide-pi+ -1) sy))
                 ((= sx 0) (x87-wide-const fcw (wide-scale +wide-pi+ -2) sy))
                 (t (x87-wide-const fcw (wmul +wide-pi+ (wide-const 3 4)) sy))))
          ((fzero-p :ext80 x) (x87-wide-const fcw (wide-scale +wide-pi+ -1) sy))
          ((= sx 0) (x87-pack (ash sy 79) 0))
          (t (x87-wide-const fcw +wide-pi+ sy)))))

(defun x87-atan (fcw y x)
  "FPATAN: the angle of the point (X, Y), arctan(Y/X) in the quadrant of the signs, under the FCW"
  (declare (type u16 fcw) (type (unsigned-byte 80) y x))
  (let ((de (if (or (x87-denormal-p y) (x87-denormal-p x)) +x87-de+ 0)))
    (cond ((or (x87-unsupported-p y) (x87-unsupported-p x)) (x87-pack +x87-indefinite+ +x87-ie+))
          ((or (x87-nan-p y) (x87-nan-p x)) (x87-nan2 x y))
          ((or (fzero-p :ext80 y) (fzero-p :ext80 x) (finf-p :ext80 y) (finf-p :ext80 x))
           (let ((r (x87-atan-special fcw y x))) (x87-pack (x87-val r) (logior (x87-flags r) de))))
          (t (let ((r (x87-from-wide fcw (wide-atan2 (x87-wide y) (x87-wide x)))))
               (x87-pack (x87-val r) (logior (x87-flags r) de)))))))

(defun x87-exp2m1 (fcw x)
  "F2XM1: 2^X - 1 under the FCW ([SDM] F2XM1, Table 3-18); a finite |X| > 1 (\"the result is
   undefined\") gives X with PE, an infinity its limit (an Intel core, [X87HOST])"
  (declare (type u16 fcw) (type (unsigned-byte 80) x))
  (let ((de (if (x87-denormal-p x) +x87-de+ 0)))
    (cond ((x87-unsupported-p x) (x87-pack +x87-indefinite+ +x87-ie+))
          ((x87-nan-p x) (x87-nan2 x x))
          ((fzero-p :ext80 x) (x87-pack x 0))
          ((finf-p :ext80 x) (x87-pack (if (= (bit-at x 79) 0) x #xBFFF8000000000000000) 0))
          ((= (flt :ext80 #x3FFF8000000000000000 (fabs :ext80 x)) 1) (x87-pack x +x87-pe+))
          ;; 2^1 - 1 and 2^-1 - 1 are exact, the only ones: 1 and -0.5, PE as every computed result
          ((= (fabs :ext80 x) #x3FFF8000000000000000)
           (x87-pack (if (= (bit-at x 79) 0) #x3FFF8000000000000000 #xBFFE8000000000000000) +x87-pe+))
          (t (let ((r (x87-from-wide fcw (wide-exp2m1 (x87-wide x)))))
               (x87-pack (x87-val r) (logior (x87-flags r) de)))))))

(defun x87-ylog (fcw y l)
  "Y (finite, not zero) times the :ext144 logarithm L (rounded to odd, not zero): the exact product
   rounded once, its range the product's own"
  (declare (type u16 fcw) (type (unsigned-byte 80) y) (type wide l))
  (x87-from-parts fcw (logxor (bit-at y 79) (fsign :ext144 l)) (+ (funit-exp :ext80 y) (funit-exp :ext144 l))
                  (wrap 256 (* (fsig :ext80 y) (fsig :ext144 l)))))

(defun x87-log2 (fcw y x)
  "FYL2X: Y log2(X) under the FCW ([SDM] FYL2X, Table 3-50: as the product of Y and log2 X, whose
   log2 0 is -infinity, with ZE where Y is finite and not zero, and a negative X invalid)"
  (declare (type u16 fcw) (type (unsigned-byte 80) y x))
  (let ((de (if (or (x87-denormal-p y) (x87-denormal-p x)) +x87-de+ 0))
        (sy (bit-at y 79)) (one #x3FFF8000000000000000))
    (cond ((or (x87-unsupported-p y) (x87-unsupported-p x)) (x87-pack +x87-indefinite+ +x87-ie+))
          ((or (x87-nan-p y) (x87-nan-p x)) (x87-nan2 x y))
          ((and (= (bit-at x 79) 1) (not (fzero-p :ext80 x))) (x87-pack +x87-indefinite+ +x87-ie+))
          ((fzero-p :ext80 x)
           (cond ((fzero-p :ext80 y) (x87-pack +x87-indefinite+ +x87-ie+))
                 ((finf-p :ext80 y) (x87-pack (finfinity :ext80 (- 1 sy)) 0))
                 (t (x87-pack (finfinity :ext80 (- 1 sy)) (logior +x87-ze+ de)))))
          ((finf-p :ext80 x)
           (if (fzero-p :ext80 y) (x87-pack +x87-indefinite+ +x87-ie+) (x87-pack (finfinity :ext80 sy) de)))
          ((= x one)
           (if (finf-p :ext80 y) (x87-pack +x87-indefinite+ +x87-ie+) (x87-pack (ash sy 79) de)))
          ;; log2 X is finite and not zero: its sign, below or above 1
          ((fzero-p :ext80 y) (x87-pack (ash (logxor sy (flt :ext80 x one)) 79) de))
          ((finf-p :ext80 y) (x87-pack (finfinity :ext80 (logxor sy (flt :ext80 x one))) de))
          (t (let ((r (x87-ylog fcw y (wide-log2 (x87-wide x)))))
               (x87-pack (x87-val r) (logior (x87-flags r) de)))))))

(defun x87-log2p1 (fcw y x)
  "FYL2XP1: Y log2(X + 1) under the FCW ([SDM] FYL2XP1, Table 3-51); X out of its range
   (\"undefined\"): X <= -1 gives X with PE, -infinity is invalid, any other X Y log2(X + 1) (an
   Intel core, [X87HOST])"
  (declare (type u16 fcw) (type (unsigned-byte 80) y x))
  (let ((de (if (or (x87-denormal-p y) (x87-denormal-p x)) +x87-de+ 0))
        (sy (bit-at y 79)) (sx (bit-at x 79)))
    (cond ((or (x87-unsupported-p y) (x87-unsupported-p x)) (x87-pack +x87-indefinite+ +x87-ie+))
          ((or (x87-nan-p y) (x87-nan-p x)) (x87-nan2 x y))
          ((finf-p :ext80 x)
           (if (or (= sx 1) (fzero-p :ext80 y)) (x87-pack +x87-indefinite+ +x87-ie+) (x87-pack (finfinity :ext80 sy) de)))
          ((= (fle :ext80 x #xBFFF8000000000000000) 1) (x87-pack x (logior +x87-pe+ de)))
          ((fzero-p :ext80 x)
           (if (finf-p :ext80 y) (x87-pack +x87-indefinite+ +x87-ie+) (x87-pack (ash (logxor sy sx) 79) de)))
          ((fzero-p :ext80 y) (x87-pack (ash (logxor sy sx) 79) de))
          ((finf-p :ext80 y) (x87-pack (finfinity :ext80 (logxor sy sx)) de))
          (t (let* ((w (x87-wide x))
                    ;; in range: |X| <= 1 - sqrt(2)/2 (below 0.2929); else log2 of X + 1, exact there
                    (l (if (= (flt :ext80 (fabs :ext80 x) #x3FFD95F619980C4336F7) 1)
                           (wide-log2p1 w)
                           (wide-log2 (wadd +wide-one+ w))))
                    (r (x87-ylog fcw y l)))
               (x87-pack (x87-val r) (logior (x87-flags r) de)))))))
