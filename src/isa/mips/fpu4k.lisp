;;;; fpu4k.lisp - the VR4300's FPU (coprocessor 1): MIPS III's single, double, word and long, FR=0 and FR=1, FCR31, unimplemented operations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translated from [AETHER64] src/cpu/cop1.c (the register file, the
;;;; operand checks, finish, the arithmetic, conversions, compares, the
;;;; moves) and include/aether64/r4300.h (FCR31); [VR4300UM] ch. 7 "FPU",
;;;; [MIPSIV] for the instructions. The arithmetic is core's IEEE
;;;; primitives (src/core/float.lisp), exactly; what the VR4300 does
;;;; differently is written around them here. Every DEFMIPS here is the
;;;; VR4300's only.
;;;;
;;;; Registers: 32 FPRs of 64 bits (mips-fpd). Status.FR selects the
;;;; model: FR=1, 32 registers, a 32-bit access the low word; FR=0 (MIPS
;;;; I), doubles in even registers, and a 32-bit move of odd register n is
;;;; the high word of n-1. An operation's three fields differ (measured on
;;;; hardware, [AETHER64] cop1.c): fs reads the even register of the pair
;;;; with FR=0 (its low word for a single), ft the register as numbered,
;;;; fd writes the register as numbered, a 32-bit result clearing its high
;;;; word. FCR31 (mips-fcr31): RM bits 1..0 (nearest, zero, +inf, -inf),
;;;; Flags 6..2, Enables 11..7, Cause 17..12 (each I U O Z V from bit 0,
;;;; Cause also E, unimplemented), C 23, FS 24. FCR0 reads 0A00h.
;;;;
;;;; The VR4300's rules ([AETHER64] cop1.c header):
;;;;   - NaNs are MIPS's legacy encoding: a NaN whose fraction's top bit is
;;;;     SET is signaling, clear is quiet (IEEE 754-2008's the other way
;;;;     round); the default NaN is 7FBFFFFFh / 7FF7FFFFFFFFFFFFh;
;;;;   - an operation on a denormal or a quiet NaN is unimplemented (FPE,
;;;;     Cause.E alone); a signaling NaN is invalid (the default NaN when
;;;;     the trap is not enabled);
;;;;   - a tiny result (underflow, tininess after rounding, or a denormal
;;;;     result) is unimplemented, unless FS is set and neither the
;;;;     underflow nor the inexact trap is enabled: then it is flushed (to
;;;;     zero, or to the smallest normal where the rounding mode points away
;;;;     from zero) and signals underflow and inexact;
;;;;   - a conversion to an integer of a NaN, an infinity, a denormal or a
;;;;     value out of range is unimplemented (not invalid); the 64-bit ones
;;;;     reach +-2^53 only; a long to a float beyond +-2^55 is unimplemented;
;;;;   - every computational instruction but MOV rewrites Cause; a raised
;;;;     condition sets its Cause bit, an enabled one traps (FPE, the
;;;;     destination unwritten), the others accumulate in Flags. CTC1 to
;;;;     FCR31 traps at once when a Cause bit is set with its Enable, or E;
;;;;   - compares handle every operand (no unimplemented); a signaling
;;;;     compare (cond bit 3) is invalid on any NaN;
;;;;   - an encoding of the FPU it does not have, with CU1 set, is
;;;;     unimplemented, not reserved: c1's (the generic COP1 operation, a
;;;;     format or function it lacks), DCFC1, DCTC1, rs 9 to 15, and BC1
;;;;     with a condition above 3.
;;;; Every FPU exception is precise. Coprocessor unusable (Status.CU1 clear,
;;;; Cause.CE 1) comes first.
;;;;
;;;; LLE only (';; LLE:'): CTC1's FPE takes in Cause.CE the coprocessor
;;;; number of the instruction after it (an HLE build: 0).
;;;; Not described: the FPU's cycles (they depend on the operands).

(in-package :isa.mips)

;;; ---- FCR31 ------------------------------------------------------------------------

(defconstant +f4-i+ 1)                  ; inexact
(defconstant +f4-u+ 2)                  ; underflow
(defconstant +f4-o+ 4)                  ; overflow
(defconstant +f4-z+ 8)                  ; division by zero
(defconstant +f4-v+ 16)                 ; invalid
(defconstant +f4-e+ 32)                 ; unimplemented (Cause only)
(defconstant +f4-c+ #x800000)           ; the condition
(defconstant +f4-fs+ #x1000000)         ; flush tiny results
(defconstant +f4-cause+ #x3F000)
(defconstant +f4-write+ #x0183FFFF)     ; what CTC1 writes

(defun vr4300-fp-raise (cpu bits)
  "signal the IEEE conditions BITS (I U O Z V): each sets its Cause bit;
   the enabled ones raise the FPE (-> 1), the others set their Flag (-> 0)"
  (declare (type mips cpu) (type (unsigned-byte 8) bits))
  (let* ((f (mips-fcr31 cpu)) (enabled (bit-field f 7 5)))
    (setf (mips-fcr31 cpu) (logior f (ash bits 12) (ash (logand bits (wrap 5 (lognot enabled))) 2)))
    (if (/= (logand bits enabled) 0)
        (progn (with-isa (vr4300) (raise :float)) 1)
        0)))

(defun vr4300-fp-unimplemented (cpu)
  "an unimplemented operation: Cause is E alone, and the FPE (no enable)"
  (declare (type mips cpu))
  (setf (mips-fcr31 cpu) (logior (logand (mips-fcr31 cpu) (wrap 32 (lognot +f4-cause+))) (ash +f4-e+ 12)))
  (with-isa (vr4300) (raise :float)))

(defun vr4300-fp-flags (flags)
  "core's IEEE flags (float.lisp: invalid 1, divide 2, overflow 4,
   underflow 8, inexact 16) as FCR31's (I 1, U 2, O 4, Z 8, V 16)"
  (declare (type (unsigned-byte 8) flags))
  (logior (if (/= (logand flags +fflag-invalid+) 0) +f4-v+ 0)
          (if (/= (logand flags +fflag-divzero+) 0) +f4-z+ 0)
          (if (/= (logand flags +fflag-overflow+) 0) +f4-o+ 0)
          (if (/= (logand flags +fflag-underflow+) 0) +f4-u+ 0)
          (if (/= (logand flags +fflag-inexact+) 0) +f4-i+ 0)))

;; FCR31.RM as core's rounding mode code (float.lisp: 0 nearest even, 2
;; toward zero, 3 toward +inf, 4 toward -inf)
(defmacro fp-rm () '(case (wrap 2 (mips-fcr31 cpu)) (0 0) (1 2) (2 3) (t 4)))
(defmacro fp-rm-nearest-p () '(= (wrap 2 (mips-fcr31 cpu)) 0))

(defmacro fp-clear-cause ()
  '(setf (mips-fcr31 cpu) (logand (mips-fcr31 cpu) (wrap 32 (lognot +f4-cause+)))))

;;; ---- the register file ([AETHER64] r4300_fpr_read32 ... src_fs ft fd) ------------------

(defmacro fr-on () '(/= (logand (vr-status) +vr-fr+) 0))

(defun vr4300-fpr-read32 (cpu n)
  "FPR N as a 32-bit move reads it"
  (declare (type mips cpu) (type (unsigned-byte 8) n))
  (if (fr-on)
      (wrap 32 (aref (mips-fpd cpu) n))
      (let ((pair (aref (mips-fpd cpu) (logand n 30))))
        (if (= (bit-at n 0) 1) (ash pair -32) (wrap 32 pair)))))

(defun vr4300-fpr-write32 (cpu n v)
  "a 32-bit move of V to FPR N: its low word, or with FR=0 and N odd the
   high word of N-1; the other word kept"
  (declare (type mips cpu) (type (unsigned-byte 8) n) (type (unsigned-byte 32) v))
  (let* ((i (if (fr-on) n (logand n 30)))
         (shift (if (and (not (fr-on)) (= (bit-at n 0) 1)) 32 0))
         (r (aref (mips-fpd cpu) i)))
    (setf (aref (mips-fpd cpu) i)
          (logior (logand r (wrap 64 (lognot (ash #xFFFFFFFF shift)))) (ash v shift)))
    nil))

(defun vr4300-fpr-read64 (cpu n)
  (declare (type mips cpu) (type (unsigned-byte 8) n))
  (aref (mips-fpd cpu) (if (fr-on) n (logand n 30))))

(defun vr4300-fpr-write64 (cpu n v)
  (declare (type mips cpu) (type (unsigned-byte 8) n) (type (unsigned-byte 64) v))
  (setf (aref (mips-fpd cpu) (if (fr-on) n (logand n 30))) v)
  nil)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun fp-wide-p (fmt) (member fmt '(:f64 :l))))

;; an operation's fs (the even register with FR=0), ft and fd (as numbered)
(defmacro fs-val (fmt n)
  `(let ((r (aref (mips-fpd cpu) (if (fr-on) ,n (logand ,n 30)))))
     ,(if (fp-wide-p fmt) 'r '(wrap 32 r))))
(defmacro ft-val (fmt n)
  (if (fp-wide-p fmt) `(aref (mips-fpd cpu) ,n) `(wrap 32 (aref (mips-fpd cpu) ,n))))
(defmacro fd-set (fmt n v)
  `(setf (aref (mips-fpd cpu) ,n) ,(if (fp-wide-p fmt) v `(wrap 32 ,v))))

;;; ---- operands and results ([AETHER64] classify, check_operands, finish) --------------

;; MIPS's NaNs: quiet with the fraction's top bit clear (what core calls
;; signaling, IEEE 754-2008's), signaling with it set
(defmacro mips-qnan-p (fmt x) `(fsnan-p ,fmt ,x))
(defmacro mips-snan-p (fmt x) `(let ((y ,x)) (and (fnan-p ,fmt y) (not (fsnan-p ,fmt y)))))

;; the operands A and B (B = A for one) of an operation: unimplemented for
;; a denormal or a quiet NaN, invalid for a signaling one -> t to go on
(defmacro fp-operands-ok (fmt a b)
  `(cond ((or (fsubnormal-p ,fmt ,a) (mips-qnan-p ,fmt ,a) (fsubnormal-p ,fmt ,b) (mips-qnan-p ,fmt ,b))
          (vr4300-fp-unimplemented cpu)
          nil)
         ((or (mips-snan-p ,fmt ,a) (mips-snan-p ,fmt ,b))
          (= (vr4300-fp-raise cpu +f4-v+) 0))
         (t t)))

;; (fp-finish-s cpu r flags), (fp-finish-d ...): the result R of an
;; operation that raised core's FLAGS, as the VR4300 leaves it: a tiny R
;; unimplemented or flushed (the header), the conditions signalled (an
;; enabled one traps), a NaN the default NaN. The value to write when
;; mips-exc stays 0.
(defmacro define-fp-finish (name fmt)
  (destructuring-bind (we wm) (float-format fmt)
    (let ((w (+ we wm 1)) (dnan (if (eq fmt :f32) #x7FBFFFFF #x7FF7FFFFFFFFFFFF)))
      `(defun ,name (cpu r flags)
         (declare (type mips cpu) (type (unsigned-byte ,w) r) (type (unsigned-byte 8) flags))
         (let ((bits (vr4300-fp-flags flags)) (v r))
           (when (or (/= (logand flags +fflag-underflow+) 0) (fsubnormal-p ,fmt r))
             (if (or (= (logand (mips-fcr31 cpu) +f4-fs+) 0)
                     (/= (logand (bit-field (mips-fcr31 cpu) 7 5) (logior +f4-u+ +f4-i+)) 0))
                 (vr4300-fp-unimplemented cpu)
                 ;; flushed: zero, or the smallest normal of the sign where
                 ;; the mode rounds away from zero (+inf for a positive, -inf
                 ;; for a negative)
                 (let* ((neg (bit-at r ,(1- w))) (rm (wrap 2 (mips-fcr31 cpu)))
                        (zero (ash neg ,(1- w))))
                   (setq bits (logior bits +f4-u+ +f4-i+)
                         v (if (or (and (= rm 2) (= neg 0)) (and (= rm 3) (= neg 1)))
                               (logior zero ,(ash 1 wm))
                               zero)))))
           (when (and (= (mips-exc cpu) 0) (/= bits 0))
             (vr4300-fp-raise cpu bits))
           (if (fnan-p ,fmt v) ,dnan v))))))

(define-fp-finish fp-finish-s :f32)
(define-fp-finish fp-finish-d :f64)

(defmacro fp-finish (fmt r flags)
  `(,(if (eq fmt :f32) 'fp-finish-s 'fp-finish-d) cpu ,r ,flags))

;; write the finished V to fd unless the operation trapped
(defmacro fp-result (fmt r flags)
  `(let ((v (fp-finish ,fmt ,r ,flags)))
     (when (= (mips-exc cpu) 0) (fd-set ,fmt fd v))))

;;; ---- arithmetic ([AETHER64] fp_arith): ADD SUB MUL DIV SQRT ABS NEG ------------------

;; OP of core (fadd ...) on fs and ft in FCR31's rounding mode (round to
;; nearest even written apart: the host's floats)
(defmacro fp-binary (fmt op)
  `(with-cop 1
     (fp-clear-cause)
     (let ((a (fs-val ,fmt fs)) (b (ft-val ,fmt ft)))
       (when (fp-operands-ok ,fmt a b)
         (fp-result ,fmt (if (fp-rm-nearest-p) (,op ,fmt :rne a b) (,op ,fmt (fp-rm) a b))
                    (fflags ,op ,fmt (fp-rm) a b :tiny :after))))))

(defmips add.s (:only :vr4300) (:asm "add.s" fd fs ft) (:doc "Floating Point Add, single")
  (fp-binary :f32 fadd))
(defmips add.d (:only :vr4300) (:asm "add.d" fd fs ft) (:doc "Floating Point Add, double")
  (fp-binary :f64 fadd))
(defmips sub.s (:only :vr4300) (:asm "sub.s" fd fs ft) (:doc "Floating Point Subtract, single")
  (fp-binary :f32 fsub))
(defmips sub.d (:only :vr4300) (:asm "sub.d" fd fs ft) (:doc "Floating Point Subtract, double")
  (fp-binary :f64 fsub))
(defmips mul.s (:only :vr4300) (:asm "mul.s" fd fs ft) (:doc "Floating Point Multiply, single")
  (fp-binary :f32 fmul))
(defmips mul.d (:only :vr4300) (:asm "mul.d" fd fs ft) (:doc "Floating Point Multiply, double")
  (fp-binary :f64 fmul))
(defmips div.s (:only :vr4300) (:asm "div.s" fd fs ft) (:doc "Floating Point Divide, single")
  (fp-binary :f32 fdiv))
(defmips div.d (:only :vr4300) (:asm "div.d" fd fs ft) (:doc "Floating Point Divide, double")
  (fp-binary :f64 fdiv))

(defmacro fp-sqrt (fmt)
  `(with-cop 1
     (fp-clear-cause)
     (let ((a (fs-val ,fmt fs)))
       (when (fp-operands-ok ,fmt a a)
         (fp-result ,fmt (if (fp-rm-nearest-p) (fsqrt ,fmt :rne a) (fsqrt ,fmt (fp-rm) a))
                    (fflags fsqrt ,fmt (fp-rm) a :tiny :after))))))

(defmips sqrt.s (:only :vr4300) (:asm "sqrt.s" fd fs) (:doc "Floating Point Square Root, single")
  (fp-sqrt :f32))
(defmips sqrt.d (:only :vr4300) (:asm "sqrt.d" fd fs) (:doc "Floating Point Square Root, double")
  (fp-sqrt :f64))

;; ABS, NEG: the operand checks of an operation (a NaN is no plain sign
;; change here), no condition of their own
(defmacro fp-sign (fmt op)
  `(with-cop 1
     (fp-clear-cause)
     (let ((a (fs-val ,fmt fs)))
       (when (fp-operands-ok ,fmt a a)
         (fp-result ,fmt (,op ,fmt a) 0)))))

(defmips abs.s (:only :vr4300) (:asm "abs.s" fd fs) (:doc "Floating Point Absolute Value, single")
  (fp-sign :f32 fabs))
(defmips abs.d (:only :vr4300) (:asm "abs.d" fd fs) (:doc "Floating Point Absolute Value, double")
  (fp-sign :f64 fabs))
(defmips neg.s (:only :vr4300) (:asm "neg.s" fd fs) (:doc "Floating Point Negate, single")
  (fp-sign :f32 fneg))
(defmips neg.d (:only :vr4300) (:asm "neg.d" fd fs) (:doc "Floating Point Negate, double")
  (fp-sign :f64 fneg))

;; MOV: a copy of the whole 64-bit register (both formats), no checks, and
;; Cause left as the instruction before set it
(defmips mov.s (:only :vr4300) (:asm "mov.s" fd fs) (:doc "Floating Point Move, single")
  (with-cop 1 (fd-set :f64 fd (fs-val :f64 fs))))
(defmips mov.d (:only :vr4300) (:asm "mov.d" fd fs) (:doc "Floating Point Move, double")
  (with-cop 1 (fd-set :f64 fd (fs-val :f64 fs))))

;;; ---- conversions ([AETHER64] fp_cvt_float, fp_to_int, fp_from_int) ---------------------

;; CVT.S.D, CVT.D.S: the operand checks of an operation
(defmacro fp-cvt (to from)
  `(with-cop 1
     (fp-clear-cause)
     (let ((a (fs-val ,from fs)))
       (when (fp-operands-ok ,from a a)
         (fp-result ,to (fcvt ,to ,from (fp-rm) a) (fflags fcvt ,to ,from (fp-rm) a :tiny :after))))))

(defmips cvt.s.d (:only :vr4300) (:asm "cvt.s.d" fd fs) (:doc "Floating Point Convert to Single, from double")
  (fp-cvt :f32 :f64))
(defmips cvt.d.s (:only :vr4300) (:asm "cvt.d.s" fd fs) (:doc "Floating Point Convert to Double, from single")
  (fp-cvt :f64 :f32))

;; to an integer of WIDTH bits in the rounding mode RM (a keyword, or
;; (fp-rm) for CVT): a NaN, an infinity, a denormal or a value outside the
;; range (a word: [-2^31, 2^31); a long: (-2^53, 2^53)) unimplemented; an
;; inexact one signals inexact
(defmacro fp-to-int (fmt width rm)
  `(with-cop 1
     (fp-clear-cause)
     (let ((a (fs-val ,fmt fs)))
       (if (or (fnan-p ,fmt a) (finf-p ,fmt a) (fsubnormal-p ,fmt a))
           (vr4300-fp-unimplemented cpu)
           (let* ((r (fround-int ,fmt ,rm a))
                  (v (fcvt-to-int ,fmt :rtz r ,(- (ash 1 63)) ,(1- (ash 1 63)))))
             (if ,(if (= width 32)
                      `(or (>= v ,(ash 1 31)) (< v ,(- (ash 1 31))))
                      `(or (>= v ,(ash 1 53)) (<= v ,(- (ash 1 53)))))
                 (vr4300-fp-unimplemented cpu)
                 (when (or (= (feq ,fmt r a) 1) (= (vr4300-fp-raise cpu +f4-i+) 0))
                   (setf (aref (mips-fpd cpu) fd) (wrap ,width v)))))))))

(defmacro define-fp-to-ints ()
  `(progn
     ,@(loop for (op rm) in '((round :rne) (trunc :rtz) (ceil :rup) (floor :rdn) (cvt (fp-rm)))
             append (loop for (to width) in '((w 32) (l 64))
                          append (loop for (from fmt) in '((s :f32) (d :f64))
                                       for name = (intern (format nil "~A.~A.~A" op to from) :isa.mips)
                                       collect `(defmips ,name (:only :vr4300)
                                                  (:asm ,(string-downcase (symbol-name name)) fd fs)
                                                  (:doc ,(format nil "Floating Point ~:(~A~) to ~A, from ~A"
                                                                 op (if (eq to 'w) "Word" "Long")
                                                                 (if (eq from 's) "single" "double")))
                                                  (fp-to-int ,fmt ,width ,rm)))))))

(define-fp-to-ints)

;; from a word or a long (beyond +-2^55 unimplemented)
(defmacro fp-from-int (width fmt)
  `(with-cop 1
     (fp-clear-cause)
     (let ((v ,(if (= width 32) '(sext 32 (fs-val :f32 fs)) '(sext 64 (fs-val :f64 fs)))))
       ,(let ((go `(fp-result ,fmt (int-to-f ,fmt (fp-rm) v) (fflags int-to-f ,fmt (fp-rm) v :tiny :after))))
          (if (= width 32)
              go
              `(if (or (>= v ,(ash 1 55)) (< v ,(- (ash 1 55))))
                   (vr4300-fp-unimplemented cpu)
                   ,go))))))

(defmips cvt.s.w (:only :vr4300) (:asm "cvt.s.w" fd fs) (:doc "Floating Point Convert to Single, from word")
  (fp-from-int 32 :f32))
(defmips cvt.d.w (:only :vr4300) (:asm "cvt.d.w" fd fs) (:doc "Floating Point Convert to Double, from word")
  (fp-from-int 32 :f64))
(defmips cvt.s.l (:only :vr4300) (:asm "cvt.s.l" fd fs) (:doc "Floating Point Convert to Single, from long")
  (fp-from-int 64 :f32))
(defmips cvt.d.l (:only :vr4300) (:asm "cvt.d.l" fd fs) (:doc "Floating Point Convert to Double, from long")
  (fp-from-int 64 :f64))

;;; ---- compares ([AETHER64] fp_compare): C.cond.fmt ------------------------------------
;;; The condition's bits: 0 true if unordered, 1 if equal, 2 if less, 3
;;; signaling (invalid on any NaN, not only a signaling one). C <- the result.

(defmacro fp-compare (fmt cnd)
  `(with-cop 1
     (fp-clear-cause)
     (let* ((a (fs-val ,fmt fs)) (b (ft-val ,fmt ft))
            (un (or (fnan-p ,fmt a) (fnan-p ,fmt b))))
       (when (or (not un)
                 ,@(unless (logbitp 3 cnd) `((not (or (mips-snan-p ,fmt a) (mips-snan-p ,fmt b)))))
                 (= (vr4300-fp-raise cpu +f4-v+) 0))
         (if (or ,@(when (logbitp 2 cnd) `((and (not un) (= (flt ,fmt a b) 1))))
                 ,@(when (logbitp 1 cnd) `((and (not un) (= (feq ,fmt a b) 1))))
                 ,@(when (logbitp 0 cnd) '(un)))
             (setf (mips-fcr31 cpu) (logior (mips-fcr31 cpu) +f4-c+))
             (setf (mips-fcr31 cpu) (logand (mips-fcr31 cpu) (wrap 32 (lognot +f4-c+)))))))))

(defmacro define-fp-compares ()
  `(progn
     ,@(loop for cnd from 0 below 16
             for c in '(f un eq ueq olt ult ole ule sf ngle seq ngl lt nge le ngt)
             append (loop for (from fmt) in '((s :f32) (d :f64))
                          for name = (intern (format nil "C.~A.~A" c from) :isa.mips)
                          collect `(defmips ,name (:only :vr4300)
                                     (:asm ,(string-downcase (symbol-name name)) fs ft)
                                     (:doc ,(format nil "Floating Point Compare ~(~A~), ~A"
                                                    c (if (eq from 's) "single" "double")))
                                     (fp-compare ,fmt ,cnd))))))

(define-fp-compares)

;;; ---- branches ([AETHER64] fp_branch) ---------------------------------------------

(defmips bc1f (:only :vr4300) (:asm "bc1f" (b-rel offset)) (:doc "Branch on FP False")
  (with-cop 1 (when (= (bit-at (mips-fcr31 cpu) 23) 0) (branch-to (branch-target offset)))))
(defmips bc1t (:only :vr4300) (:asm "bc1t" (b-rel offset)) (:doc "Branch on FP True")
  (with-cop 1 (when (= (bit-at (mips-fcr31 cpu) 23) 1) (branch-to (branch-target offset)))))
(defmips bc1fl (:only :vr4300) (:asm "bc1fl" (b-rel offset)) (:doc "Branch on FP False Likely")
  (with-cop 1 (if (= (bit-at (mips-fcr31 cpu) 23) 0) (branch-to (branch-target offset)) (nullify))))
(defmips bc1tl (:only :vr4300) (:asm "bc1tl" (b-rel offset)) (:doc "Branch on FP True Likely")
  (with-cop 1 (if (= (bit-at (mips-fcr31 cpu) 23) 1) (branch-to (branch-target offset)) (nullify))))

;;; ---- moves ([AETHER64] cop1_execute, write_fcr31, cop1_load_store) ---------------------

(defmips mfc1 (:only :vr4300) (:asm "mfc1" rt fs) (:doc "Move Word from Floating Point")
  (with-cop 1 (set-reg gpr rt (reg32 (vr4300-fpr-read32 cpu fs)))))
(defmips dmfc1 (:only :vr4300) (:asm "dmfc1" rt fs) (:doc "Doubleword Move from Floating Point")
  (with-cop 1 (set-reg gpr rt (vr4300-fpr-read64 cpu fs))))
(defmips mtc1 (:only :vr4300) (:asm "mtc1" rt fs) (:doc "Move Word to Floating Point")
  (with-cop 1 (vr4300-fpr-write32 cpu fs (wrap 32 (reg gpr rt)))))
(defmips dmtc1 (:only :vr4300) (:asm "dmtc1" rt fs) (:doc "Doubleword Move to Floating Point")
  (with-cop 1 (vr4300-fpr-write64 cpu fs (reg gpr rt))))

;; CFC1: FCR0 (0A00h, the implementation and revision), FCR31, else 0
(defmips cfc1 (:only :vr4300) (:asm "cfc1" rt rd) (:doc "Move Control Word from Floating Point")
  (with-cop 1 (set-reg gpr rt (reg32 (case rd (0 #x0A00) (31 (mips-fcr31 cpu)) (t 0))))))

;; CTC1: only FCR31, through its mask; a Cause bit whose Enable is set, or
;; E, traps at once
(defmips ctc1 (:only :vr4300) (:asm "ctc1" rt rd) (:doc "Move Control Word to Floating Point")
  (with-cop 1
    (when (= rd 31)
      (let ((f (logand (wrap 32 (reg gpr rt)) +f4-write+)))
        (setf (mips-fcr31 cpu) f)
        (when (/= (logand (bit-field f 12 6) (logior (bit-field f 7 5) +f4-e+)) 0)
          (build-case
            (:hle nil)
            ;; LLE: Cause.CE takes the coprocessor of the next instruction (a hardware oddity)
            (t (let ((pa (vr4300-vtop cpu (wrap 64 (sext 32 (mips-npc cpu))))))
                 (when (< pa #x100000000)
                   (let ((word (vr-phys-read 32 pa)))
                     (when (= (ash word -28) 4)
                       (setf (mips-ce cpu) (ldb (byte 2 26) word))))))))
          (raise :float))))))

;; what the FPU has no instruction for: unimplemented
(defmipsenc dcfc1 "01000100011 rt:5 fs:5 00000000000" :in (:vr4300) :args "t,S" :pinfo nil)
(defmipsenc dctc1 "01000100111 rt:5 fs:5 00000000000" :in (:vr4300) :args "t,S" :pinfo nil)
(defmips dcfc1 (:only :vr4300) (:asm "dcfc1" rt fs) (:doc "(no instruction: unimplemented, [AETHER64] cop1.c)")
  (with-cop 1 (vr4300-fp-unimplemented cpu)))
(defmips dctc1 (:only :vr4300) (:asm "dctc1" rt fs) (:doc "(no instruction: unimplemented, [AETHER64] cop1.c)")
  (with-cop 1 (vr4300-fp-unimplemented cpu)))
(defmips c1 (:only :vr4300) (:asm "c1" cofun) (:doc "Coprocessor 1 Operation (none: unimplemented)")
  (with-cop 1 (vr4300-fp-unimplemented cpu)))
;; rs 8 to 15 but the four BC1 (rs 8, condition 0 to 3): no instruction
;; either ("c1x" is no assembler's mnemonic: the decoder's name for them)
(defmipsenc c1x "01000101 cofun:24" :in (:vr4300) :args "" :pinfo nil)
(defmips c1x (:only :vr4300) (:asm "c1x" cofun) (:doc "(no instruction: unimplemented, [AETHER64] cop1.c)")
  (with-cop 1 (vr4300-fp-unimplemented cpu)))

;; the loads and stores, through FR's register file
(defmips lwc1 (:only :vr4300) (:asm "lwc1" ft (simm imm) rs) (:doc "Load Word to Floating Point")
  (with-cop 1 (with-vaddr (a (vaddr rs imm) :load 4) (vr4300-fpr-write32 cpu ft (mem 32 a)))))
(defmips ldc1 (:only :vr4300) (:asm "ldc1" ft (simm imm) rs) (:doc "Load Doubleword to Floating Point")
  (with-cop 1 (with-vaddr (a (vaddr rs imm) :load 8) (vr4300-fpr-write64 cpu ft (mem 64 a)))))
(defmips swc1 (:only :vr4300) (:asm "swc1" ft (simm imm) rs) (:doc "Store Word from Floating Point")
  (with-cop 1 (with-vaddr (a (vaddr rs imm) :store 4) (set-mem 32 a (vr4300-fpr-read32 cpu ft)))))
(defmips sdc1 (:only :vr4300) (:asm "sdc1" ft (simm imm) rs) (:doc "Store Doubleword from Floating Point")
  (with-cop 1 (with-vaddr (a (vaddr rs imm) :store 8) (set-mem 64 a (vr4300-fpr-read64 cpu ft)))))
