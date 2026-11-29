;;;; fpu.lisp - PPU scalar floating point and the FPSCR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; FPRs hold doubles. Arithmetic is exact (sfp.lisp) in all four rounding
;;;; modes of FPSCR[RN]; single-precision instructions round once, to single,
;;;; and store the result as a double.
;;;;
;;;; FPSCR effects modelled exactly (with all exceptions disabled, as LV2
;;;; runs user code): FX, VX and FEX summaries; OX, UX, ZX, XX; VXSNAN, VXISI,
;;;; VXIDI, VXZDZ, VXIMZ, VXVC, VXSQRT, VXCVI; FR and FI; FPRF. NaN results
;;;; follow Book I: the first NaN operand in the order FRA, FRB, FRC, made
;;;; quiet (and cut to single precision by the single forms), else the
;;;; default QNaN. Rc = 1 copies FX FEX VX OX to CR1.
;;;;
;;;; TODO: enabled exceptions (VE/OE/UE/ZE/XE = 1: no FRT update on invalid
;;;; or zero divide, scaled results on overflow/underflow, the program
;;;; interrupt); NI (non-IEEE) mode; fres and frsqrte give the correctly
;;;; rounded value where the Cell gives its estimate (the estimate tables
;;;; are not modelled); fctiw/mffs write 0 to the undefined high word.

;;; FPSCR bits, MSB-0 within the 32-bit FPSCR

(in-package :lps3.ppu)

(defconstant +fx+ 0) (defconstant +fex+ 1) (defconstant +vx+ 2) (defconstant +ox+ 3)
(defconstant +ux+ 4) (defconstant +zx+ 5) (defconstant +xx+ 6) (defconstant +vxsnan+ 7)
(defconstant +vxisi+ 8) (defconstant +vxidi+ 9) (defconstant +vxzdz+ 10) (defconstant +vximz+ 11)
(defconstant +vxvc+ 12) (defconstant +fr+ 13) (defconstant +fi+ 14)
(defconstant +vxsoft+ 21) (defconstant +vxsqrt+ 22) (defconstant +vxcvi+ 23)
(defconstant +ve+ 24) (defconstant +oe+ 25) (defconstant +ue+ 26) (defconstant +ze+ 27) (defconstant +xe+ 28)

(defmacro fpscr-bit (i) `(msb-bit 32 (ppu-fpscr cpu) ,i))
(defmacro set-fpscr-bit (i v) `(setf (ppu-fpscr cpu) (dpb ,v (byte 1 (- 31 ,i)) (ppu-fpscr cpu))))
(defmacro fpscr-rn () `(bit-field (ppu-fpscr cpu) 0 2))
;; the exception bits (sticky; their 0 -> 1 transition sets FX)
(defconstant +fpscr-exc-mask+ #x1FF80700)

;; recompute the VX and FEX summaries
(defun fpscr-summary (cpu)
  (declare (type ppu cpu))
  ;; VX: any VX* bit. FEX: (VX&VE) | (OX&OE) | (UX&UE) | (ZX&ZE) | (XX&XE);
  ;; the enables VE..XE (bits 24..28) are in the order of VX..XX (2..6)
  (let* ((f (ppu-fpscr cpu))
         (vx (b2i (/= (logand f #x01F80700) 0)))
         (fex (b2i (/= (logand (bit-field f 3 5) (logior (ash vx 4) (bit-field f 25 4))) 0))))
    (setf (ppu-fpscr cpu) (dpb vx (byte 1 29) (dpb fex (byte 1 30) f)))))

;; set the exception bit i (and FX when it was clear)
(defun fp-raise (cpu i)
  (declare (type ppu cpu) (type (unsigned-byte 5) i))
  (when (= (fpscr-bit i) 0)
    (set-fpscr-bit i 1)
    (set-fpscr-bit +fx+ 1)))

;; FPRF of a double result: C FL FG FE FU
(defun fprf-class (d)
  (declare (type (unsigned-byte 64) d))
  (let ((neg (= (f64-sign d) 1)))
    (cond ((f64-nan-p d) #b10001)
          ((f64-inf-p d) (if neg #b01001 #b00101))
          ((f64-zero-p d) (if neg #b10010 #b00010))
          ((= (f64-expf d) 0) (if neg #b11000 #b10100))
          (t (if neg #b01000 #b00100)))))

;; after an arithmetic instruction producing r: FR FI from ppu-fpx, the
;; sticky OX UX XX, FPRF, summaries
(defun fp-commit (cpu r)
  (declare (type ppu cpu) (type (unsigned-byte 64) r))
  (let ((x (ppu-fpx cpu)))
    (set-fpscr-bit +fr+ (bit-at x 1))
    (set-fpscr-bit +fi+ (bit-at x 0))
    (when (= (bit-at x 0) 1) (fp-raise cpu +xx+))
    (when (= (bit-at x 2) 1) (fp-raise cpu +ox+))
    (when (= (bit-at x 3) 1) (fp-raise cpu +ux+))
    (setf (ppu-fpscr cpu) (dpb (fprf-class r) (byte 5 12) (ppu-fpscr cpu)))
    (fpscr-summary cpu)
    r))

;; CR1 <- FX FEX VX OX
(defmacro rc-cr1 () `(when (= rc 1) (set-cr-field 1 (msb-field 32 (ppu-fpscr cpu) 0 4))))

;; an invalid operation: raise bit i, give the default QNaN
(defun fp-invalid (cpu i)
  (declare (type ppu cpu))
  (fp-raise cpu i)
  (setf (ppu-fpx cpu) 0)
  +f64-qnan+)

;; the NaN result when one of a, b, c is a NaN: VXSNAN for any signalling
;; operand, then the first NaN of a, b, c made quiet (cut to single when sgl)
(defun fp-nan (cpu sgl a b c)
  (declare (type ppu cpu) (type (unsigned-byte 64) a b c))
  (when (or (f64-snan-p a) (f64-snan-p b) (f64-snan-p c)) (fp-raise cpu +vxsnan+))
  (setf (ppu-fpx cpu) 0)
  (let ((n (f64-quiet (cond ((f64-nan-p a) a) ((f64-nan-p b) b) (t c)))))
    (if (= sgl 1) (logand n #xFFFFFFFFE0000000) n)))

(defmacro any-nan (&rest xs) `(or ,@(mapcar (lambda (x) `(f64-nan-p ,x)) xs)))

(defun fp-add-op (cpu sgl a b)
  (declare (type ppu cpu) (type (unsigned-byte 64) a b))
  (cond ((any-nan a b) (fp-nan cpu sgl a b b))
        ((and (f64-inf-p a) (f64-inf-p b))
         (if (= (f64-sign a) (f64-sign b)) (progn (setf (ppu-fpx cpu) 0) a) (fp-invalid cpu +vxisi+)))
        ((f64-inf-p a) (setf (ppu-fpx cpu) 0) a)
        ((f64-inf-p b) (setf (ppu-fpx cpu) 0) b)
        (t (sf-add cpu sgl (fpscr-rn) a b))))

(defun fp-mul-op (cpu sgl a c)
  (declare (type ppu cpu) (type (unsigned-byte 64) a c))
  (cond ((any-nan a c) (fp-nan cpu sgl a c c))
        ((or (and (f64-inf-p a) (f64-zero-p c)) (and (f64-zero-p a) (f64-inf-p c)))
         (fp-invalid cpu +vximz+))
        ((or (f64-inf-p a) (f64-inf-p c))
         (setf (ppu-fpx cpu) 0)
         (logior +f64-inf+ (ash (logxor (f64-sign a) (f64-sign c)) 63)))
        (t (sf-mul cpu sgl (fpscr-rn) a c))))

(defun fp-div-op (cpu sgl a b)
  (declare (type ppu cpu) (type (unsigned-byte 64) a b))
  (let ((s (ash (logxor (f64-sign a) (f64-sign b)) 63)))
    (cond ((any-nan a b) (fp-nan cpu sgl a b b))
          ((and (f64-inf-p a) (f64-inf-p b)) (fp-invalid cpu +vxidi+))
          ((and (f64-zero-p a) (f64-zero-p b)) (fp-invalid cpu +vxzdz+))
          ((f64-inf-p a) (setf (ppu-fpx cpu) 0) (logior +f64-inf+ s))
          ((f64-inf-p b) (setf (ppu-fpx cpu) 0) s)
          ((f64-zero-p b) (fp-raise cpu +zx+) (setf (ppu-fpx cpu) 0) (logior +f64-inf+ s))
          (t (sf-div cpu sgl (fpscr-rn) a b)))))

;; a * c + b (b already negated by the subtract forms; nb is the original
;; b, which a NaN result must keep)
(defun fp-fma-op (cpu sgl a c b nb)
  (declare (type ppu cpu) (type (unsigned-byte 64) a c b nb))
  (cond ((any-nan a nb c) (fp-nan cpu sgl a nb c))
        ((or (and (f64-inf-p a) (f64-zero-p c)) (and (f64-zero-p a) (f64-inf-p c)))
         (fp-invalid cpu +vximz+))
        ((or (f64-inf-p a) (f64-inf-p c))
         (let ((ps (logxor (f64-sign a) (f64-sign c))))
           (if (and (f64-inf-p b) (/= ps (f64-sign b)))
               (fp-invalid cpu +vxisi+)
               (progn (setf (ppu-fpx cpu) 0) (logior +f64-inf+ (ash ps 63))))))
        ((f64-inf-p b) (setf (ppu-fpx cpu) 0) b)
        (t (sf-fma cpu sgl (fpscr-rn) a c b))))

(defun fp-sqrt-op (cpu sgl b)
  (declare (type ppu cpu) (type (unsigned-byte 64) b))
  (cond ((f64-nan-p b) (fp-nan cpu sgl b b b))
        ((f64-zero-p b) (setf (ppu-fpx cpu) 0) b)
        ((= (f64-sign b) 1) (fp-invalid cpu +vxsqrt+))
        ((f64-inf-p b) (setf (ppu-fpx cpu) 0) b)
        (t (sf-sqrt cpu sgl (fpscr-rn) b))))

;; an arithmetic instruction: FRT <- the result, FPSCR, CR1
(defmacro fp-arith (expr)
  `(progn (setf (fpr frt) (fp-commit cpu ,expr)) (rc-cr1)))

;; the instruction definitions: (op 63 double, 59 single)
(defmacro def-fp-arith (name dname op xo fields asm-ops doc expr)
  `(progn
     (defppu ,name ((63 6) ,fields (,xo 5) "rc:1") (:asm ,(ppu-mnemonic name) ,@asm-ops) (:doc ,doc)
       (let ((sgl 0)) (fp-arith ,expr)))
     ,@(when dname
         `((defppu ,dname ((59 6) ,fields (,xo 5) "rc:1") (:asm ,(ppu-mnemonic dname) ,@asm-ops)
             (:doc ,(concatenate 'string doc " Single"))
             (let ((sgl 1)) (fp-arith ,expr)))))))

(defmacro negb (x) `(logxor ,x (ash 1 63)))
;; -(r) unless r is a NaN
(defmacro neg-result (r)
  (let ((v (gensym "R"))) `(let ((,v ,r)) (if (f64-nan-p ,v) ,v (negb ,v)))))

(def-fp-arith fadd fadds 63 21 "frt:5 fra:5 frb:5 00000" (frt fra frb) "Floating Add"
  (fp-add-op cpu sgl (fpr fra) (fpr frb)))
(def-fp-arith fsub fsubs 63 20 "frt:5 fra:5 frb:5 00000" (frt fra frb) "Floating Subtract"
  (let ((b (fpr frb))) (if (f64-nan-p b) (fp-add-op cpu sgl (fpr fra) b) (fp-add-op cpu sgl (fpr fra) (negb b)))))
(def-fp-arith fmul fmuls 63 25 "frt:5 fra:5 00000 frc:5" (frt fra frc) "Floating Multiply"
  (fp-mul-op cpu sgl (fpr fra) (fpr frc)))
(def-fp-arith fdiv fdivs 63 18 "frt:5 fra:5 frb:5 00000" (frt fra frb) "Floating Divide"
  (fp-div-op cpu sgl (fpr fra) (fpr frb)))
(def-fp-arith fsqrt fsqrts 63 22 "frt:5 00000 frb:5 00000" (frt frb) "Floating Square Root"
  (fp-sqrt-op cpu sgl (fpr frb)))
(def-fp-arith fmadd fmadds 63 29 "frt:5 fra:5 frb:5 frc:5" (frt fra frc frb) "Floating Multiply-Add"
  (fp-fma-op cpu sgl (fpr fra) (fpr frc) (fpr frb) (fpr frb)))
(def-fp-arith fmsub fmsubs 63 28 "frt:5 fra:5 frb:5 frc:5" (frt fra frc frb) "Floating Multiply-Subtract"
  (fp-fma-op cpu sgl (fpr fra) (fpr frc) (negb (fpr frb)) (fpr frb)))
(def-fp-arith fnmadd fnmadds 63 31 "frt:5 fra:5 frb:5 frc:5" (frt fra frc frb)
  "Floating Negative Multiply-Add"
  (neg-result (fp-fma-op cpu sgl (fpr fra) (fpr frc) (fpr frb) (fpr frb))))
(def-fp-arith fnmsub fnmsubs 63 30 "frt:5 fra:5 frb:5 frc:5" (frt fra frc frb)
  "Floating Negative Multiply-Subtract"
  (neg-result (fp-fma-op cpu sgl (fpr fra) (fpr frc) (negb (fpr frb)) (fpr frb))))

;; fres: 1/b rounded to single (the Cell gives a 12-bit estimate: TODO)
(defppu fres ((59 6) "frt:5 00000 frb:5 00000" (24 5) "rc:1") (:asm "fres" frt frb)
  (:doc "Floating Reciprocal Estimate Single")
  (fp-arith (fp-div-op cpu 1 #x3FF0000000000000 (fpr frb))))

;; frsqrte: 1/sqrt(b), from the rounded root (the Cell gives an estimate: TODO)
(defppu frsqrte ((63 6) "frt:5 00000 frb:5 00000" (26 5) "rc:1") (:asm "frsqrte" frt frb)
  (:doc "Floating Reciprocal Square Root Estimate")
  (fp-arith (let ((b (fpr frb)))
              (cond ((f64-nan-p b) (fp-nan cpu 0 b b b))
                    ((f64-zero-p b) (fp-raise cpu +zx+) (setf (ppu-fpx cpu) 0)
                     (logior +f64-inf+ (ash (f64-sign b) 63)))
                    ((= (f64-sign b) 1) (fp-invalid cpu +vxsqrt+))
                    ((f64-inf-p b) (setf (ppu-fpx cpu) 0) 0)
                    (t (fp-div-op cpu 0 #x3FF0000000000000 (sf-sqrt cpu 0 (fpscr-rn) b)))))))

(defppu fsel ((63 6) "frt:5 fra:5 frb:5 frc:5" (23 5) "rc:1") (:asm "fsel" frt fra frc frb)
  (:doc "Floating Select")
  (let ((a (fpr fra)))
    (setf (fpr frt) (if (and (not (f64-nan-p a)) (or (f64-zero-p a) (= (f64-sign a) 0)))
                        (fpr frc) (fpr frb)))
    (rc-cr1)))

;;; moves (no FPSCR change)

(defmacro def-fp-move (name xo doc expr)
  `(defppu ,name ((63 6) "frt:5 00000 frb:5" (,xo 10) "rc:1") (:asm ,(ppu-mnemonic name) frt frb)
     (:doc ,doc)
     (let ((b (fpr frb))) (setf (fpr frt) ,expr) (rc-cr1))))

(def-fp-move fmr 72 "Floating Move Register" b)
(def-fp-move fneg 40 "Floating Negate" (negb b))
(def-fp-move fabs 264 "Floating Absolute Value" (wrap 63 b))
(def-fp-move fnabs 136 "Floating Negative Absolute Value" (logior b (ash 1 63)))

;;; rounding and conversion

(defppu frsp ((63 6) "frt:5 00000 frb:5" (12 10) "rc:1") (:asm "frsp" frt frb)
  (:doc "Floating Round to Single-Precision")
  (fp-arith (let ((b (fpr frb)))
              (cond ((f64-nan-p b) (fp-nan cpu 1 b b b))
                    ((or (f64-inf-p b) (f64-zero-p b)) (setf (ppu-fpx cpu) 0) b)
                    (t (sf-pack cpu 1 (f64-sign b) (f64-exp b) (f64-sig b) (fpscr-rn)))))))

;; to a signed integer of width bits with rounding mode rn; FPRF unchanged
(defmacro fp-to-int (width rn)
  `(let* ((b (fpr frb))
          (r (if (f64-nan-p b)
                 (progn (when (f64-snan-p b) (fp-raise cpu +vxsnan+))
                        (setf (ppu-fpx cpu) +fpx-cvi+)
                        ,(if (= width 32) #x80000000 #x8000000000000000))
                 (sf-to-int cpu b ,rn ,width 1))))
     (if (/= (logand (ppu-fpx cpu) +fpx-cvi+) 0)
         (progn (fp-raise cpu +vxcvi+) (set-fpscr-bit +fr+ 0) (set-fpscr-bit +fi+ 0))
         (progn (set-fpscr-bit +fr+ (bit-at (ppu-fpx cpu) 1))
                (set-fpscr-bit +fi+ (bit-at (ppu-fpx cpu) 0))
                (when (= (bit-at (ppu-fpx cpu) 0) 1) (fp-raise cpu +xx+))))
     (fpscr-summary cpu)
     (setf (fpr frt) (wrap ,width r))
     (rc-cr1)))

(defppu fctiw ((63 6) "frt:5 00000 frb:5" (14 10) "rc:1") (:asm "fctiw" frt frb)
  (:doc "Floating Convert To Integer Word")
  (fp-to-int 32 (fpscr-rn)))
(defppu fctiwz ((63 6) "frt:5 00000 frb:5" (15 10) "rc:1") (:asm "fctiwz" frt frb)
  (:doc "Floating Convert To Integer Word with round toward Zero")
  (fp-to-int 32 1))
(defppu fctid ((63 6) "frt:5 00000 frb:5" (814 10) "rc:1") (:asm "fctid" frt frb)
  (:doc "Floating Convert To Integer Doubleword")
  (fp-to-int 64 (fpscr-rn)))
(defppu fctidz ((63 6) "frt:5 00000 frb:5" (815 10) "rc:1") (:asm "fctidz" frt frb)
  (:doc "Floating Convert To Integer Doubleword with round toward Zero")
  (fp-to-int 64 1))

(defppu fcfid ((63 6) "frt:5 00000 frb:5" (846 10) "rc:1") (:asm "fcfid" frt frb)
  (:doc "Floating Convert From Integer Doubleword")
  (fp-arith (sf-from-int cpu 0 (fpscr-rn) (sext 64 (fpr frb)))))

;;; compare

;; CR field bf and FPCC <- FL FG FE FU of a ? b
(defmacro fp-compare (a b)
  `(let* ((x ,a) (y ,b)
          (c (if (any-nan x y)
                 #b0001
                 (let ((kx (if (= (f64-sign x) 1) (- (wrap 63 x)) (wrap 63 x)))
                       (ky (if (= (f64-sign y) 1) (- (wrap 63 y)) (wrap 63 y))))
                   (cond ((< kx ky) #b1000) ((> kx ky) #b0100) (t #b0010))))))
     (setf (ppu-fpscr cpu) (dpb c (byte 4 12) (ppu-fpscr cpu)))
     (set-cr-field bf c)
     c))

(defppu fcmpu ((63 6) "bf:3 .. fra:5 frb:5" (0 10) ".") (:asm "fcmpu" bf fra frb)
  (:doc "Floating Compare Unordered")
  (let ((a (fpr fra)) (b (fpr frb)))
    (fp-compare a b)
    (when (or (f64-snan-p a) (f64-snan-p b)) (fp-raise cpu +vxsnan+))
    (fpscr-summary cpu)))

(defppu fcmpo ((63 6) "bf:3 .. fra:5 frb:5" (32 10) ".") (:asm "fcmpo" bf fra frb)
  (:doc "Floating Compare Ordered")
  (let ((a (fpr fra)) (b (fpr frb)))
    (fp-compare a b)
    (cond ((or (f64-snan-p a) (f64-snan-p b))
           (fp-raise cpu +vxsnan+)
           (when (= (fpscr-bit +ve+) 0) (fp-raise cpu +vxvc+)))
          ((any-nan a b) (fp-raise cpu +vxvc+)))
    (fpscr-summary cpu)))

;;; FPSCR moves

(defppu mffs ((63 6) "frt:5 ..... ....." (583 10) "rc:1") (:asm "mffs" frt)
  (:doc "Move From FPSCR")
  (setf (fpr frt) (ppu-fpscr cpu))
  (rc-cr1))

;; the 4-bit field n of the FPSCR <- v; FEX and VX follow the summaries
(defmacro set-fpscr-field (n v)
  `(setf (ppu-fpscr cpu) (dpb ,v (byte 4 (* 4 (- 7 ,n))) (ppu-fpscr cpu))))

(defppu mtfsf ((63 6) ". flm:8 . frb:5" (711 10) "rc:1") (:asm "mtfsf" flm frb)
  (:doc "Move To FPSCR Fields")
  (let ((v (wrap 32 (fpr frb))))
    (dotimes (i 8)
      (when (= (msb-bit 8 flm i) 1)
        (set-fpscr-field i (msb-field 32 v (* 4 i) 4))))
    (fpscr-summary cpu)
    (rc-cr1)))

(defppu mtfsfi ((63 6) "bf:3 ....... u:4 ." (134 10) "rc:1") (:asm "mtfsfi" bf u)
  (:doc "Move To FPSCR Field Immediate")
  (set-fpscr-field bf u)
  (fpscr-summary cpu)
  (rc-cr1))

(defppu mtfsb0 ((63 6) "bt:5 ..... ....." (70 10) "rc:1") (:asm "mtfsb0" bt)
  (:doc "Move To FPSCR Bit 0")
  (set-fpscr-bit bt 0)
  (fpscr-summary cpu)
  (rc-cr1))

(defppu mtfsb1 ((63 6) "bt:5 ..... ....." (38 10) "rc:1") (:asm "mtfsb1" bt)
  (:doc "Move To FPSCR Bit 1")
  (if (= (msb-bit 32 +fpscr-exc-mask+ bt) 1) (fp-raise cpu bt) (set-fpscr-bit bt 1))
  (fpscr-summary cpu)
  (rc-cr1))

;; CR field bf <- FPSCR field bfa; the exception bits copied are cleared
(defppu mcrfs ((63 6) "bf:3 .. bfa:3 .. ....." (64 10) ".") (:asm "mcrfs" bf bfa)
  (:doc "Move to Condition Register from FPSCR")
  (set-cr-field bf (msb-field 32 (ppu-fpscr cpu) (* 4 bfa) 4))
  (setf (ppu-fpscr cpu)
        (logand (ppu-fpscr cpu)
                (wrap 32 (lognot (logand (ash #xF (* 4 (- 7 bfa)))
                                         (logior +fpscr-exc-mask+ #x80000000))))))
  (fpscr-summary cpu))
