;;;; alu.lisp - the VAX integer instructions: moves, arithmetic, logic, conversions, shifts, extended multiply and divide, INDEX.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Integer Arithmetic and Logical Instructions" *(unverified:
;;;; every fact of this file, the condition codes of each instruction
;;;; included, is from memory)*. A result is written after the reads of
;;;; the instruction; the condition codes are written as the manual's page
;;;; writes them, each a field of PSL (docs/norm.md topic 2). An integer
;;;; overflow with PSL<IV> set is the integer overflow trap (type 1) after
;;;; the instruction (its result written); an integer divide by zero is
;;;; always the divide by zero trap (type 2).

(in-package :isa.vax)

(defmacro msb (sz x) `(bit-at ,x ,(1- sz)))
(defmacro zbit (x) `(b2i (= ,x 0)))

;; N and Z of an SZ-bit result, V cleared, C kept (MOV, BIS, MCOM ...)
(defmacro cc-move (sz r) `(set-reg-fields psl n (msb ,sz ,r) z (zbit ,r) v 0))
;; ... and C cleared (TST, the conversions)
(defmacro cc-test (sz r) `(set-reg-fields psl n (msb ,sz ,r) z (zbit ,r) v 0 c 0))

;; the integer overflow trap when V is set and PSL<IV> enables it
(defmacro overflow-trap ()
  `(when (and (= (reg-field psl v) 1) (= (reg-field psl iv) 1))
     (arith-trap +arith-int-ovf+)))

;; ADD: A + B (+ CIN) = R
(defmacro cc-add (sz a b r &optional (cin 0))
  `(set-reg-fields psl n (msb ,sz ,r) z (zbit ,r) v (add-overflow ,sz ,a ,b ,cin) c (carry-out ,sz ,a ,b ,cin)))
;; SUB: A - B (- BIN) = R, C the borrow
(defmacro cc-sub (sz a b r &optional (bin 0))
  `(set-reg-fields psl n (msb ,sz ,r) z (zbit ,r) v (sub-overflow ,sz ,a ,b ,bin) c (borrow-out ,sz ,a ,b ,bin)))
;; CMP: A against B, V cleared
(defmacro cc-cmp (sz a b)
  `(set-reg-fields psl n (b2i (< (sext ,sz ,a) (sext ,sz ,b))) z (b2i (= ,a ,b)) v 0
                   c (b2i (< ,a ,b))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vax-name (fmt &rest args)
    (intern (string-upcase (apply #'format nil fmt args)) :isa.vax))
  (defparameter *vax-int-sizes* '((b 8) (w 16) (l 32)) "the integer data types by letter"))

;;; ---- MOV MOVZ MCOM MNEG CLR TST PUSHL --------------------------------------------

(defmacro def-int-family (fmt sizes (&rest ops) &body body)
  "the instruction FMT (a format string of the size letter) for each of SIZES, SZ its width"
  `(progn ,@(loop for (l sz) in sizes
                  collect `(defvax ,(vax-name fmt l) ,ops ,@(subst sz 'sz body)))))

(def-int-family "mov~A" ((b 8) (w 16) (l 32)) (src dst)
  (:doc "MOVx src.rx, dst.wx")
  (put dst src)
  (cc-move sz src))

(defvax movq (src dst)
  (:doc "MOVQ src.rq, dst.wq")
  (put dst src)
  (cc-move 64 src))

(defvax movo (src dst)
  (:doc "MOVO src.ro, dst.wo")
  (put dst src)
  (cc-move 128 src))

(defvax movzbw (src dst) (:doc "MOVZBW") (put dst src) (set-reg-fields psl n 0 z (zbit src) v 0))
(defvax movzbl (src dst) (:doc "MOVZBL") (put dst src) (set-reg-fields psl n 0 z (zbit src) v 0))
(defvax movzwl (src dst) (:doc "MOVZWL") (put dst src) (set-reg-fields psl n 0 z (zbit src) v 0))

(def-int-family "mcom~A" ((b 8) (w 16) (l 32)) (src dst)
  (:doc "MCOMx src.rx, dst.wx: the one's complement")
  (let ((r (wrap sz (lognot src))))
    (put dst r)
    (cc-move sz r)))

(def-int-family "mneg~A" ((b 8) (w 16) (l 32)) (src dst)
  (:doc "MNEGx src.rx, dst.wx: 0 - src")
  (let ((r (wrap sz (- src))))
    (put dst r)
    (cc-sub sz 0 src r)
    (overflow-trap)))

;; CLRB CLRW; CLRF (= CLRL), CLRD (= CLRQ, CLRG), CLRH (= CLRO): the
;; floating names are the table's first mnemonic of the opcode
(defvax clrb (dst) (:doc "CLRB") (put dst 0) (set-reg-fields psl n 0 z 1 v 0))
(defvax clrw (dst) (:doc "CLRW") (put dst 0) (set-reg-fields psl n 0 z 1 v 0))
(defvax clrf (dst) (:doc "CLRL, CLRF") (put dst 0) (set-reg-fields psl n 0 z 1 v 0))
(defvax clrd (dst) (:doc "CLRQ, CLRD, CLRG") (put dst 0) (set-reg-fields psl n 0 z 1 v 0))
(defvax clrh (dst) (:doc "CLRO, CLRH") (put dst 0) (set-reg-fields psl n 0 z 1 v 0))

(def-int-family "tst~A" ((b 8) (w 16) (l 32)) (src)
  (:doc "TSTx src.rx")
  (cc-test sz src))

(defvax pushl (src)
  (:doc "PUSHL src.rl: -(SP) <- src")
  (push32 src)
  (cc-move 32 src))

;;; ---- MOVA PUSHA -----------------------------------------------------------------

(defvax movab (src dst) (:doc "MOVAx src.ax, dst.wl") (put dst src) (cc-move 32 src))
(defvax movaw (src dst) (:doc "MOVAx src.ax, dst.wl") (put dst src) (cc-move 32 src))
(defvax moval (src dst) (:doc "MOVAx src.ax, dst.wl") (put dst src) (cc-move 32 src))
(defvax movaq (src dst) (:doc "MOVAx src.ax, dst.wl") (put dst src) (cc-move 32 src))
(defvax movah (src dst) (:doc "MOVAx src.ax, dst.wl") (put dst src) (cc-move 32 src))
(defvax pushab (src) (:doc "PUSHAx src.ax") (push32 src) (cc-move 32 src))
(defvax pushaw (src) (:doc "PUSHAx src.ax") (push32 src) (cc-move 32 src))
(defvax pushal (src) (:doc "PUSHAx src.ax") (push32 src) (cc-move 32 src))
(defvax pushaq (src) (:doc "PUSHAx src.ax") (push32 src) (cc-move 32 src))
(defvax pushah (src) (:doc "PUSHAx src.ax") (push32 src) (cc-move 32 src))

;;; ---- ADD SUB INC DEC ADWC SBWC ADAWI ------------------------------------------------

(def-int-family "add~A2" ((b 8) (w 16) (l 32)) (add sum)
  (:doc "ADDx2 add.rx, sum.mx")
  (let ((r (wrap sz (+ sum add))))
    (put sum r) (cc-add sz sum add r) (overflow-trap)))
(def-int-family "add~A3" ((b 8) (w 16) (l 32)) (add1 add2 sum)
  (:doc "ADDx3 add1.rx, add2.rx, sum.wx")
  (let ((r (wrap sz (+ add2 add1))))
    (put sum r) (cc-add sz add2 add1 r) (overflow-trap)))
(def-int-family "sub~A2" ((b 8) (w 16) (l 32)) (sub dif)
  (:doc "SUBx2 sub.rx, dif.mx: dif - sub")
  (let ((r (wrap sz (- dif sub))))
    (put dif r) (cc-sub sz dif sub r) (overflow-trap)))
(def-int-family "sub~A3" ((b 8) (w 16) (l 32)) (sub min dif)
  (:doc "SUBx3 sub.rx, min.rx, dif.wx: min - sub")
  (let ((r (wrap sz (- min sub))))
    (put dif r) (cc-sub sz min sub r) (overflow-trap)))
(def-int-family "inc~A" ((b 8) (w 16) (l 32)) (sum)
  (:doc "INCx sum.mx")
  (let ((r (wrap sz (+ sum 1))))
    (put sum r) (cc-add sz sum 1 r) (overflow-trap)))
(def-int-family "dec~A" ((b 8) (w 16) (l 32)) (dif)
  (:doc "DECx dif.mx")
  (let ((r (wrap sz (- dif 1))))
    (put dif r) (cc-sub sz dif 1 r) (overflow-trap)))

(defvax adwc (add sum)
  (:doc "ADWC add.rl, sum.ml: sum + add + C")
  (let* ((ci (reg-field psl c)) (r (wrap 32 (+ sum add ci))))
    (put sum r) (cc-add 32 sum add r ci) (overflow-trap)))
(defvax sbwc (sub dif)
  (:doc "SBWC sub.rl, dif.ml: dif - sub - C")
  (let* ((bi (reg-field psl c)) (r (wrap 32 (- dif sub bi))))
    (put dif r) (cc-sub 32 dif sub r bi) (overflow-trap)))

;; ADAWI: an interlocked add of an aligned word; a memory operand not on a
;; word boundary is a reserved operand fault
(defvax adawi (add sum)
  (:doc "ADAWI add.rw, sum.mw")
  (if (and (not (loc-reg-p sum-loc)) (= (bit-at sum-loc 0) 1))
      (raise :reserved-operand)
      (let ((r (wrap 16 (+ sum add))))
        (put sum r) (cc-add 16 sum add r) (overflow-trap))))

;;; ---- CMP BIT BIS BIC XOR ---------------------------------------------------------------

(def-int-family "cmp~A" ((b 8) (w 16) (l 32)) (src1 src2)
  (:doc "CMPx src1.rx, src2.rx")
  (cc-cmp sz src1 src2))
(def-int-family "bit~A" ((b 8) (w 16) (l 32)) (mask src)
  (:doc "BITx mask.rx, src.rx: the AND tested")
  (cc-move sz (logand mask src)))
(def-int-family "bis~A2" ((b 8) (w 16) (l 32)) (mask dst)
  (:doc "BISx2 mask.rx, dst.mx: OR") (let ((r (logior dst mask))) (put dst r) (cc-move sz r)))
(def-int-family "bis~A3" ((b 8) (w 16) (l 32)) (mask src dst)
  (:doc "BISx3") (let ((r (logior src mask))) (put dst r) (cc-move sz r)))
(def-int-family "bic~A2" ((b 8) (w 16) (l 32)) (mask dst)
  (:doc "BICx2 mask.rx, dst.mx: dst AND NOT mask")
  (let ((r (logand dst (wrap sz (lognot mask))))) (put dst r) (cc-move sz r)))
(def-int-family "bic~A3" ((b 8) (w 16) (l 32)) (mask src dst)
  (:doc "BICx3") (let ((r (logand src (wrap sz (lognot mask))))) (put dst r) (cc-move sz r)))
(def-int-family "xor~A2" ((b 8) (w 16) (l 32)) (mask dst)
  (:doc "XORx2") (let ((r (logxor dst mask))) (put dst r) (cc-move sz r)))
(def-int-family "xor~A3" ((b 8) (w 16) (l 32)) (mask src dst)
  (:doc "XORx3") (let ((r (logxor src mask))) (put dst r) (cc-move sz r)))

;;; ---- MUL DIV --------------------------------------------------------------------------

;; the SZ-bit product of the signed A and B: V when it does not fit
(defmacro do-mul (sz a b dst)
  `(let* ((p (* (sext ,sz ,a) (sext ,sz ,b))) (r (wrap ,sz p)))
     (put ,dst r)
     (set-reg-fields psl n (msb ,sz r) z (zbit r) v (b2i (/= (sext ,sz r) p)) c 0)
     (overflow-trap)))

(def-int-family "mul~A2" ((b 8) (w 16) (l 32)) (mulr prod)
  (:doc "MULx2 mulr.rx, prod.mx") (do-mul sz prod mulr prod))
(def-int-family "mul~A3" ((b 8) (w 16) (l 32)) (mulr muld prod)
  (:doc "MULx3 mulr.rx, muld.rx, prod.wx") (do-mul sz muld mulr prod))

;; the quotient of the signed DIVD by DIVR, truncated toward zero; a zero
;; divisor or an overflow leaves the dividend as the quotient, V set
(defmacro do-div (sz divr divd quo)
  `(if (= ,divr 0)
       (progn (put ,quo ,divd)
              (set-reg-fields psl n (msb ,sz ,divd) z (zbit ,divd) v 1 c 0)
              (arith-trap +arith-int-div+))
       (let* ((q (truncate (sext ,sz ,divd) (sext ,sz ,divr))) (r (wrap ,sz q)))
         (put ,quo r)
         (set-reg-fields psl n (msb ,sz r) z (zbit r) v (b2i (/= (sext ,sz r) q)) c 0)
         (overflow-trap))))

(def-int-family "div~A2" ((b 8) (w 16) (l 32)) (divr quo)
  (:doc "DIVx2 divr.rx, quo.mx") (do-div sz divr quo quo))
(def-int-family "div~A3" ((b 8) (w 16) (l 32)) (divr divd quo)
  (:doc "DIVx3 divr.rx, divd.rx, quo.wx") (do-div sz divr divd quo))

;; EMUL: the 64-bit mulr * muld + add, all signed
(defvax emul (mulr muld add prod)
  (:doc "EMUL mulr.rl, muld.rl, add.rl, prod.wq")
  (let ((r (wrap 64 (+ (* (sext 32 mulr) (sext 32 muld)) (sext 32 add)))))
    (put prod r)
    (set-reg-fields psl n (msb 64 r) z (zbit r) v 0 c 0)))

;; EDIV: the 64-bit divd by divr; the remainder has the dividend's sign. A
;; zero divisor or a quotient past 32 bits: quo <- divd<31:0>, rem <- 0, V
(defvax ediv (divr divd quo rem)
  (:doc "EDIV divr.rl, divd.rq, quo.wl, rem.wl")
  (if (= divr 0)
      (progn (put quo (wrap 32 divd)) (put rem 0)
             (set-reg-fields psl n (msb 32 divd) z (zbit (wrap 32 divd)) v 1 c 0)
             (arith-trap +arith-int-div+))
      (let ((q (truncate (sext 64 divd) (sext 32 divr))) (m (rem (sext 64 divd) (sext 32 divr))))
        (if (/= (sext 32 (wrap 32 q)) q)
            (progn (put quo (wrap 32 divd)) (put rem 0)
                   (set-reg-fields psl n (msb 32 divd) z (zbit (wrap 32 divd)) v 1 c 0)
                   (overflow-trap))
            (let ((r (wrap 32 q)))
              (put quo r) (put rem (wrap 32 m))
              (set-reg-fields psl n (msb 32 r) z (zbit r) v 0 c 0))))))

;;; ---- conversions --------------------------------------------------------------------

;; CVT from FROM bits to TO bits: sign extended, or truncated with V when
;; the value does not fit
(defmacro def-cvt (name from to)
  `(defvax ,name (src dst)
     (:doc ,(format nil "~A src, dst" name))
     (let* ((x (sext ,from src)) (r (wrap ,to x)))
       (put dst r)
       (set-reg-fields psl n (msb ,to r) z (zbit r) v (b2i (/= (sext ,to r) x)) c 0)
       (overflow-trap))))

(def-cvt cvtbw 8 16) (def-cvt cvtbl 8 32) (def-cvt cvtwl 16 32)
(def-cvt cvtwb 16 8) (def-cvt cvtlb 32 8) (def-cvt cvtlw 32 16)

;;; ---- shifts and rotates ------------------------------------------------------------------

;; the SZ-bit arithmetic shift of SRC by the signed byte CNT: V when a bit
;; shifted out of the left differs from the sign
(defmacro do-ash (sz cnt src dst)
  `(let* ((k (sext 8 ,cnt)) (x (sext ,sz ,src))
          (p (if (>= k 0) (if (> k ,sz) (if (= x 0) 0 (ash x ,(+ sz 1))) (ash x k)) (ash x (max k ,(- sz)))))
          (r (wrap ,sz p)))
     (put ,dst r)
     (set-reg-fields psl n (msb ,sz r) z (zbit r) v (b2i (/= (sext ,sz r) p)) c 0)
     (overflow-trap)))

(defvax ashl (cnt src dst) (:doc "ASHL cnt.rb, src.rl, dst.wl") (do-ash 32 cnt src dst))
(defvax ashq (cnt src dst) (:doc "ASHQ cnt.rb, src.rq, dst.wq") (do-ash 64 cnt src dst))

(defvax rotl (cnt src dst)
  (:doc "ROTL cnt.rb, src.rl, dst.wl: rotated left by cnt modulo 32")
  (let ((r (rotl 32 src (wrap 5 cnt))))
    (put dst r)
    (cc-move 32 r)))

;;; ---- INDEX -------------------------------------------------------------------------------

;; INDEX: indexout <- (indexin + subscript) * size; a subscript outside
;; low..high is the subscript range trap (type 7), the result written
(defvax index (subscript low high size indexin indexout)
  (:doc "INDEX subscript.rl, low.rl, high.rl, size.rl, indexin.rl, indexout.wl")
  (let ((r (wrap 32 (* (+ indexin subscript) size))))
    (put indexout r)
    (set-reg-fields psl n (msb 32 r) z (zbit r) v 0 c 0)
    (when (or (< (sext 32 subscript) (sext 32 low)) (> (sext 32 subscript) (sext 32 high)))
      (arith-trap +arith-subscript+))))
