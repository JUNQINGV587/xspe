;;;; fpu.lisp - the VAX floating point instructions on the F, D, G and H formats, with core's DEC kit.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Floating-Point Instructions" *(unverified: every fact of
;;;; this file is from memory)*. The formats themselves (layout, dirty
;;;; zero, reserved operand, range, rounding) and the exact arithmetic are
;;;; core's kit (src/core/decflt.lisp: :dec-f :dec-d :dec-g :dec-h); this
;;;; file states the VAX's rules on them:
;;;;
;;;;   - an operand that is the reserved operand (sign 1, exponent 0) is
;;;;     the reserved operand fault, nothing written;
;;;;   - a result is rounded (:round) but by CVTFL and the other
;;;;     conversions to an integer without R, which truncate;
;;;;   - a result past the exponent range is the floating overflow error,
;;;;     below it the floating underflow error when PSL<FU> is set, else a
;;;;     true zero; a division by zero is the floating divide by zero
;;;;     error. The model property :float-errors says what an error is:
;;;;     :fault (every model but vax780e: nothing written, the codes kept,
;;;;     arithmetic fault types 8, 9, 10) or :trap (the VAX-11/780's first
;;;;     microcode, vax780e: the destination is written, the reserved
;;;;     operand for an overflow or a division by zero and 0 for an
;;;;     underflow, the codes set from it with V 1 but for an underflow, then
;;;;     the arithmetic trap of type 3, 4 or 5);
;;;;   - the codes: N the sign and Z a zero of the result, V 0, C 0 (C kept
;;;;     by the moves).
;;;;
;;;; H is computed as F, D and G are: core's kit keeps its 113-bit
;;;; significands exact in 64-bit limbs. EMOD and POLY (at the end) are
;;;; from [VAXARM87], the first edition of the manual (EY-3459E-DP), read.

(in-package :isa.vax)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *vax-float-letters* '((f :dec-f) (d :dec-d) (g :dec-g) (h :dec-h))))

;; reserved operand faults for the floating operands XS of FMT
(defmacro dec-check ((fmt &rest xs) &body body)
  `(if (or ,@(mapcar (lambda (x) `(dec-reserved-p ,fmt ,x)) xs))
       (raise :reserved-operand)
       (progn ,@body)))

;; the codes of a floating result R: N Z, V 0, C 0
(defmacro cc-float (fmt r)
  `(set-reg-fields psl n (dec-sign ,fmt ,r) z (b2i (= (dec-exp ,fmt ,r) 0)) v 0 c 0))

;; a floating error, KIND :overflow :underflow or :divide, as the model
;; takes it (:float-errors), the destination DST of FMT
(defmacro float-error (kind dst fmt &environment env)
  (ecase (static-value '(model-value :float-errors) env)
    (:fault `(float-fault ,(ecase kind (:overflow '+arith-flt-ovf+) (:underflow '+arith-flt-und+)
                             (:divide '+arith-flt-div+))))
    (:trap (if (eq kind :underflow)
               `(progn (put ,dst 0) (cc-float ,fmt 0) (arith-trap +arith-flt-und-trap+))
               ;; #x8000: the reserved operand, fraction 0, in every format's layout
               `(progn (put ,dst #x8000) (set-reg-fields psl n 1 z 0 v 1 c 0)
                       (arith-trap ,(if (eq kind :overflow) '+arith-flt-ovf-trap+ '+arith-div-trap+)))))))

;; write R (of status STATUS, as dec-result gives it) to DST and set the codes
(defmacro put-float (fmt dst r status)
  `(cond ((= ,status +dec-ok+) (put ,dst ,r) (cc-float ,fmt ,r))
         ((= ,status +dec-overflow+) (float-error :overflow ,dst ,fmt))
         ((= (reg-field psl fu) 1) (float-error :underflow ,dst ,fmt))
         (t (put ,dst 0) (cc-float ,fmt 0))))

;; NAME-FMT (a format string of the format letter) for each of LETTERS,
;; the symbol FMT in the body that format's kit keyword
(defmacro def-float-family (fmt-string letters ops &body body)
  `(progn ,@(loop for l in letters
                  for k = (second (assoc l *vax-float-letters*))
                  collect `(defvax ,(vax-name fmt-string l) ,ops ,@(subst k 'fmt body)))))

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
    (let ((r (if (= (dec-exp fmt src) 0) 0 (dec-negate fmt src))))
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

;;; ---- arithmetic ------------------------------------------------------------------------

;; NAME: dst <- x OP a (two operands: x is dst; three: x is b)
(defmacro def-float-op (fmt-string op two)
  `(def-float-family ,fmt-string (f d g h) ,(if two '(a dst) '(a b dst))
     (:doc ,(format nil "~A, the result rounded" fmt-string))
     (dec-check (fmt a ,(if two 'dst 'b))
       ,(let ((form `(with-dec-arith ((r st) fmt ,op ,(if two 'dst 'b) a)
                       (put-float fmt dst r st))))
          (if (eq op :div)
              `(if (= (dec-exp fmt a) 0) (float-error :divide dst fmt) ,form)
              form)))))

(def-float-op "add~A2" :add t)
(def-float-op "add~A3" :add nil)
(def-float-op "sub~A2" :sub t)
(def-float-op "sub~A3" :sub nil)
(def-float-op "mul~A2" :mul t)
(def-float-op "mul~A3" :mul nil)
(def-float-op "div~A2" :div t)
(def-float-op "div~A3" :div nil)

;; ACBx limit, add, index, displ: index <- index + add (rounded), the loop
;; on while index <= limit (add >= 0) or index >= limit (add < 0)
(def-float-family "acb~A" (f d g h) (limit add index dst)
  (:doc "ACBx limit, add, index.m, displ.bw")
  (dec-check (fmt limit add index)
    (with-dec-arith ((r st) fmt :add index add)
      (if (/= st +dec-ok+)
          (put-float fmt index r st)
          (progn
            (put index r)
            (set-reg-fields psl n (dec-sign fmt r) z (b2i (= (dec-exp fmt r) 0)) v 0)
            (when (if (= (dec-sign fmt add) 0)
                      (<= (dec-key fmt r) (dec-key fmt limit))
                      (>= (dec-key fmt r) (dec-key fmt limit)))
              (branch-to dst)))))))

;;; ---- conversions ---------------------------------------------------------------------

;; FROM to TO, rounded (exact when TO is the wider)
(defmacro def-cvt-float (name from to)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A" name))
     (dec-check (,from src)
       (with-dec-convert ((r st) ,to ,from src)
         (put-float ,to dst r st)))))

(def-cvt-float cvtfd :dec-f :dec-d) (def-cvt-float cvtfg :dec-f :dec-g) (def-cvt-float cvtfh :dec-f :dec-h)
(def-cvt-float cvtdh :dec-d :dec-h) (def-cvt-float cvtgh :dec-g :dec-h)
(def-cvt-float cvtdf :dec-d :dec-f) (def-cvt-float cvtgf :dec-g :dec-f)
(def-cvt-float cvthf :dec-h :dec-f) (def-cvt-float cvthd :dec-h :dec-d) (def-cvt-float cvthg :dec-h :dec-g)

;; an integer of N bits to FMT, rounded (exact but for a longword to F)
(defmacro def-cvt-from-int (name n fmt)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A" name))
     (let* ((i (sext ,n src)) (m (abs i)) (s (b2i (< i 0))))
       (dec-result ((r st) ,fmt s 0 m)
         (put-float ,fmt dst r st)))))

(def-cvt-from-int cvtbf 8 :dec-f) (def-cvt-from-int cvtwf 16 :dec-f) (def-cvt-from-int cvtlf 32 :dec-f)
(def-cvt-from-int cvtbd 8 :dec-d) (def-cvt-from-int cvtwd 16 :dec-d) (def-cvt-from-int cvtld 32 :dec-d)
(def-cvt-from-int cvtbg 8 :dec-g) (def-cvt-from-int cvtwg 16 :dec-g) (def-cvt-from-int cvtlg 32 :dec-g)
(def-cvt-from-int cvtbh 8 :dec-h) (def-cvt-from-int cvtwh 16 :dec-h) (def-cvt-from-int cvtlh 32 :dec-h)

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
                             ((< u -120) 0)
                             (t ,(if round
                                     `(ash (+ sig (ash 1 (- -1 u))) u)
                                     `(ash sig u)))))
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

(def-cvt-to-int cvtfb :dec-f 8 nil) (def-cvt-to-int cvtfw :dec-f 16 nil) (def-cvt-to-int cvtfl :dec-f 32 nil)
(def-cvt-to-int cvtrfl :dec-f 32 t)
(def-cvt-to-int cvtdb :dec-d 8 nil) (def-cvt-to-int cvtdw :dec-d 16 nil) (def-cvt-to-int cvtdl :dec-d 32 nil)
(def-cvt-to-int cvtrdl :dec-d 32 t)
(def-cvt-to-int cvtgb :dec-g 8 nil) (def-cvt-to-int cvtgw :dec-g 16 nil) (def-cvt-to-int cvtgl :dec-g 32 nil)
(def-cvt-to-int cvtrgl :dec-g 32 t)
(def-cvt-to-int cvthb :dec-h 8 nil) (def-cvt-to-int cvthw :dec-h 16 nil) (def-cvt-to-int cvthl :dec-h 32 nil)
(def-cvt-to-int cvtrhl :dec-h 32 t)

;;; ---- EMOD and POLY ---------------------------------------------------------------------
;;;
;;; [VAXARM87] (EY-3459E-DP), "EMOD" and "POLY", pp. 128-137.

(defconstant +unpred-poly-ro+ 12)          ; POLY: a zero argument and a reserved coefficient
(defconstant +refused-poly-trap+ 10)       ; POLY's floating overflow where errors are traps

;; the integer of N bits nearest zero of TT * 2^E (TT >= 0) with sign S: the
;; low N bits, and whether the integer fits (the overflow when it does not)
(defmacro int-part-low (tt e) `(cond ((>= ,e 32) 0) ((>= ,e 0) (wrap 32 (ash (wrap 32 ,tt) ,e)))
                                     ((<= ,e -128) 0) (t (wrap 32 (ash ,tt ,e)))))
(defmacro int-part-fits (tt e s)
  `(let ((len (cond ((>= ,e 0) (+ (integer-length ,tt) ,e)) ((<= ,e -128) 0)
                    (t (integer-length (ash ,tt ,e))))))
     (or (<= len 31)
         (and (= ,s 1) (= len 32)
              (if (>= ,e 0) (= (logcount ,tt) 1) (= (logcount (ash ,tt ,e)) 1))))))
;; the fraction bits of TT * 2^E (below the unit)
(defmacro frac-part (tt e) `(cond ((>= ,e 0) 0) ((<= ,e -128) ,tt) (t (bit-field ,tt 0 (- ,e)))))

;; EMODx mulr, mulrx, muld, int, fract: the multiplier extended by EXT low
;; fraction bits (mulrx's bits from POS), the exact product truncated
;; (before normalization) to a fraction of W bits; int its integer part,
;; fract its fraction part, rounded, of the same sign. N and Z from fract,
;; V the integer overflow (int its low bits, then the overflow trap under
;; PSL<IV>). A floating underflow of fract: the fault under PSL<FU>, else
;; int and fract 0. Floating overflow cannot happen (fract < 1; rounded, it
;; may be 1).
(defmacro def-emod (name fmt ext pos w)
  (let ((shift (- (+ (* 2 (dec-precision fmt)) ext) w)))
    `(defvax ,name (mulr mulrx muld int fract)
       (:doc ,(format nil "~A mulr, mulrx, muld, int.wl, fract" name))
       (dec-check (,fmt mulr muld)
         (if (or (= (dec-exp ,fmt mulr) 0) (= (dec-exp ,fmt muld) 0))
             (progn (put int 0) (put fract 0) (set-reg-fields psl n 0 z 1 v 0 c 0))
             (let* ((s (logxor (dec-sign ,fmt mulr) (dec-sign ,fmt muld)))
                    (a (logior (ash (dec-sig ,fmt mulr) ,ext) (bit-field mulrx ,pos ,ext)))
                    (tt (dec-mul-floor a (dec-sig ,fmt muld) ,shift))
                    (e (+ (dec-uexp ,fmt mulr) (dec-uexp ,fmt muld) ,(- shift ext)))
                    (low (int-part-low tt e))
                    (ival (wrap 32 (if (= s 1) (- low) low)))
                    (ovf (b2i (not (int-part-fits tt e s)))))
               (dec-result ((r st) ,fmt s e (frac-part tt e))
                 (cond ((/= st +dec-underflow+)
                        (put int ival) (put fract r)
                        (set-reg-fields psl n (dec-sign ,fmt r) z (b2i (= (dec-exp ,fmt r) 0)) v ovf c 0)
                        (overflow-trap))
                       ((= (reg-field psl fu) 1) (float-error :underflow fract ,fmt))
                       (t (put int 0) (put fract 0) (set-reg-fields psl n 0 z 1 v 0 c 0))))))))))

(def-emod emodf :dec-f 8 0 32)
(def-emod emodd :dec-d 8 0 64)
(def-emod emodg :dec-g 11 5 64)
(def-emod emodh :dec-h 15 1 128)

;; one step of POLY: ARG * ACC truncated to a fraction of W bits, plus C
;; aligned and truncated to W bits below the larger exponent, as sign and
;; magnitude at the unit 2^U (BODY with S, U and MAG; nothing reserved)
(defmacro with-poly-step ((s u mag) fmt w arg acc c &body body)
  (let ((p (dec-precision fmt)) (bias (dec-bias fmt)))
    `(let* ((ma (dec-sig ,fmt ,arg)) (m3 (dec-sig ,fmt ,acc)) (mc (dec-sig ,fmt ,c))
            (sp (logxor (dec-sign ,fmt ,arg) (dec-sign ,fmt ,acc))) (sc (dec-sign ,fmt ,c))
            (tm (if (or (= ma 0) (= m3 0)) 0 (dec-mul-floor ma m3 ,(- (* 2 p) w))))
            (ep (- (+ (dec-exp ,fmt ,arg) (dec-exp ,fmt ,acc)) ,(* 2 bias)))
            (ec (- (dec-exp ,fmt ,c) ,bias))
            (emax (cond ((= tm 0) ec) ((= mc 0) ep) (t (max ep ec))))
            (,u (- emax ,w))
            ;; the product at the unit 2^u: floor and whether bits were lost
            (dp (- emax ep))
            (qp (cond ((= tm 0) 0) ((>= dp 128) 0) (t (ash tm (- dp)))))
            (rp (b2i (and (/= tm 0) (if (>= dp 128) t (/= (bit-field tm 0 dp) 0)))))
            ;; the coefficient at the unit 2^u
            (dc (- (- ec ,p) ,u))
            (qc (cond ((= mc 0) 0) ((>= dc 0) (ash mc dc)) ((<= dc -128) 0) (t (ash mc dc))))
            (rc (b2i (and (/= mc 0) (< dc 0) (if (<= dc -128) t (/= (bit-field mc 0 (- dc)) 0)))))
            ;; the sum truncated: at most one of rp, rc is 1
            (pbig (or (> qp qc) (and (= qp qc) (>= rp rc))))
            (,s (cond ((= tm 0) sc) ((= mc 0) sp) ((= sp sc) sp) (pbig sp) (t sc)))
            (,mag (cond ((= sp sc) (+ qp qc))
                        (pbig (- qp qc (if (and (= rc 1) (= rp 0)) 1 0)))
                        (t (- qc qp (if (and (= rp 1) (= rc 0)) 1 0))))))
       ,@body)))

;; POLYx arg, degree, tbladdr: Horner's method over the DEGREE + 1
;; coefficients from TBLADDR (the highest order first), each step one
;; multiply truncated, one add truncated, then normalized and rounded; the
;; range checked after each step: an overflow is the fault; an underflow
;; the fault under PSL<FU>, else the step's result 0 and the evaluation
;; goes on. A degree past 31 or a reserved argument or coefficient is the
;; reserved operand fault (with a zero argument, whether a reserved
;; coefficient past C[0] faults is UNPREDICTABLE: named, refused). The
;; result in R0 (R1'R0, R3'R2'R1'R0), R3 (R5 for H) the table's end, the
;; others 0; POLYH also stores ARG in the 16 bytes below SP.
;;
;; A VAX may suspend POLY with PSL<FPD> and its state in R0-R5 after an
;; interrupt; the description takes interrupts between instructions and a
;; fault restores everything (FPD clear), so POLY begun with FPD set is
;; refused (+refused-fpd+). Where floating errors are traps (vax780e) an
;; underflow under FU is the trap at the end, the codes from the result
;; [VAXARM87] p. 232; an overflow there is not described: refused
;; (+refused-poly-trap+).
(defmacro def-poly (name fmt w)
  (let* ((n (dec-bits fmt)) (bytes (/ n 8)))
    `(defvax ,name (arg degree tbladdr)
       (:doc ,(format nil "~A arg, degree.rw, tbladdr.ab" name))
       (no-fpd
         (if (> degree 31)
             (raise :reserved-operand)
             (dec-check (,fmt arg)
               (let ((acc (rd ,n tbladdr)) (a (wrap 32 (+ tbladdr ,bytes))) (k degree) (und 0))
                 (when (dec-reserved-p ,fmt acc) (raise :reserved-operand))
                 (loop while (> k 0)
                       do (let ((c (rd ,n a)))
                            (when (dec-reserved-p ,fmt c)
                              (if (= (dec-exp ,fmt arg) 0)
                                  (unpredictable +unpred-poly-ro+)
                                  (raise :reserved-operand)))
                            (with-poly-step (s u mag) ,fmt ,w arg acc c
                              (dec-result ((r st) ,fmt s u mag)
                                (cond ((= st +dec-ok+) (setq acc r))
                                      ((= st +dec-overflow+) (poly-overflow))
                                      ((= (reg-field psl fu) 0) (setq acc 0))
                                      (t (poly-underflow) (setq acc 0 und 1)))))
                            (setq k (- k 1) a (wrap 32 (+ a ,bytes)))))
                 ,@(ecase fmt
                     (:dec-f `((set-reg r 0 acc) (set-reg r 1 0) (set-reg r 2 0) (set-reg r 3 a)))
                     ((:dec-d :dec-g)
                      `((set-reg r 0 (wrap 32 acc)) (set-reg r 1 (bit-field acc 32 32)) (set-reg r 2 0)
                        (set-reg r 3 a) (set-reg r 4 0) (set-reg r 5 0)))
                     (:dec-h `((wr 128 (wrap 32 (- (reg r 14) 16)) arg)
                               (set-reg r 0 (wrap 32 acc)) (set-reg r 1 (bit-field acc 32 32))
                               (set-reg r 2 (bit-field acc 64 32)) (set-reg r 3 (bit-field acc 96 32))
                               (set-reg r 4 0) (set-reg r 5 a))))
                 (cc-float ,fmt acc)
                 (when (= und 1) (arith-trap +arith-flt-und-trap+)))))))))

;; a POLY step's floating overflow and underflow (under FU), as the model
;; takes floating errors
(defmacro poly-overflow (&environment env)
  (ecase (static-value '(model-value :float-errors) env)
    (:fault `(float-fault +arith-flt-ovf+))
    (:trap `(refuse +refused-poly-trap+))))
(defmacro poly-underflow (&environment env)
  (ecase (static-value '(model-value :float-errors) env)
    (:fault `(float-fault +arith-flt-und+))
    (:trap nil)))

(def-poly polyf :dec-f 31)
(def-poly polyd :dec-d 63)
(def-poly polyg :dec-g 63)
(def-poly polyh :dec-h 127)
