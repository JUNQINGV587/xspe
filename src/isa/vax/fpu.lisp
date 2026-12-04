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
;;;; significands exact in 64-bit limbs. EMOD and POLY have no semantics
;;;; yet (refused as undescribed).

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
(defmacro def-cvt (name from to)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A" name))
     (dec-check (,from src)
       (with-dec-convert ((r st) ,to ,from src)
         (put-float ,to dst r st)))))

(def-cvt cvtfd :dec-f :dec-d) (def-cvt cvtfg :dec-f :dec-g) (def-cvt cvtfh :dec-f :dec-h)
(def-cvt cvtdh :dec-d :dec-h) (def-cvt cvtgh :dec-g :dec-h)
(def-cvt cvtdf :dec-d :dec-f) (def-cvt cvtgf :dec-g :dec-f)
(def-cvt cvthf :dec-h :dec-f) (def-cvt cvthd :dec-h :dec-d) (def-cvt cvthg :dec-h :dec-g)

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
