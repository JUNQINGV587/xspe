;;;; alu.lisp - the PDP-11's double and single operand instructions, word and byte, with their condition codes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] 4 *(unverified: the section numbers)*, each instruction's
;;;; page; the condition codes as [SIMH] pdp11_cpu.c computes them. A byte
;;;; instruction works on the low byte of a register (MOVB to a register
;;;; extends the sign to 16 bits), and its N is bit 7.
;;;;
;;;; The order of a double operand instruction's operands: the source is
;;;; read, then the destination's address computed, so that MOV R,(R)+
;;;; stores R as it was; on a model with :sdsd (the J-11) a register
;;;; source is read after the destination's address, and MOV R,(R)+
;;;; stores the stepped R (model.lisp; [SIMH] pdp11_cpu.c "J-11 (and F-11)
;;;; optimize away register source operand decoding"). The flag of each
;;;; write: a field of the PSW written only where the handbook writes it.

(in-package :isa.pdp11)

;; the sign bit of an SZ-bit value
(defmacro sign-of (sz v) `(bit-at ,v ,(1- sz)))
(defmacro zero-p (v) `(b2i (= ,v 0)))

;; the source value S and the destination LOC D of a double operand
;; instruction, in the model's order (header)
(defmacro with-src-dst ((s d sz) &body body &environment env)
  (let ((plain `(let ((,s (with-operand (l ss ,sz) (loc-read ,sz l))))
                  (with-operand (,d dd ,sz) ,@body))))
    (if (env-model-has env :sdsd)
        `(if (and (< ss 8) (>= dd 8))
             (with-operand (,d dd ,sz)
               (let ((,s (wrap ,sz (reg-n ss)))) ,@body))
             ,plain)
        plain)))

;;; ---- double operand -------------------------------------------------------------

(defpdp11* (mov movb) (:doc "MOV(B) src,dst: dst <- src; N Z, V 0")
  (with-src-dst (s d sz)
    (if (and (= sz 8) (loc-reg-p d))
        (set-reg-n (loc-rn d) (wrap 16 (sext 8 s)))
        (loc-write sz d s))
    (set-reg-fields psw n (sign-of sz s) z (zero-p s) v 0)))

(defpdp11* (cmp cmpb) (:doc "CMP(B) src,dst: src - dst; N Z V C")
  (with-src-dst (s d sz)
    (let* ((x (loc-read sz d)) (res (wrap sz (- s x))))
      (set-reg-fields psw n (sign-of sz res) z (zero-p res)
                      v (sub-overflow sz s x) c (b2i (< s x))))))

(defpdp11* (bit bitb) (:doc "BIT(B) src,dst: src & dst; N Z, V 0")
  (with-src-dst (s d sz)
    (let ((res (logand s (loc-read sz d))))
      (set-reg-fields psw n (sign-of sz res) z (zero-p res) v 0))))

(defpdp11* (bic bicb) (:doc "BIC(B) src,dst: dst <- ~src & dst; N Z, V 0")
  (with-src-dst (s d sz)
    (let ((res (logand (loc-read sz d) (wrap sz (lognot s)))))
      (loc-write sz d res)
      (set-reg-fields psw n (sign-of sz res) z (zero-p res) v 0))))

(defpdp11* (bis bisb) (:doc "BIS(B) src,dst: dst <- src | dst; N Z, V 0")
  (with-src-dst (s d sz)
    (let ((res (logior (loc-read sz d) s)))
      (loc-write sz d res)
      (set-reg-fields psw n (sign-of sz res) z (zero-p res) v 0))))

(defpdp11 add (:doc "ADD src,dst: dst <- src + dst; N Z V C")
  (with-src-dst (s d 16)
    (let* ((x (loc-read 16 d)) (res (wrap 16 (+ s x))))
      (loc-write 16 d res)
      (set-reg-fields psw n (sign-of 16 res) z (zero-p res)
                      v (add-overflow 16 s x) c (carry-out 16 s x)))))

(defpdp11 sub (:doc "SUB src,dst: dst <- dst - src; N Z V C (C: a borrow)")
  (with-src-dst (s d 16)
    (let* ((x (loc-read 16 d)) (res (wrap 16 (- x s))))
      (loc-write 16 d res)
      (set-reg-fields psw n (sign-of 16 res) z (zero-p res)
                      v (sub-overflow 16 x s) c (b2i (< x s))))))

;;; ---- single operand -------------------------------------------------------------
;;;
;;; (defunary (names) (x) result (flag value ...)): the operand read (as X),
;;; RESULT written back, the flags written from X and RES.

(defmacro defunary (names doc (x res) result &rest flags)
  `(defpdp11* ,names (:doc ,doc)
     (with-operand (d dd sz)
       (let* ((,x (loc-read sz d)) (,res (wrap sz ,result)))
         (declare (ignorable ,x))
         (loc-write sz d ,res)
         (set-reg-fields psw ,@flags)))))

(defpdp11* (clr clrb) (:doc "CLR(B) dst: dst <- 0; Z 1, N V C 0")
  (with-operand (d dd sz)
    (loc-write sz d 0)
    (set-reg-fields psw n 0 z 1 v 0 c 0)))

(defunary (com comb) "COM(B) dst: dst <- ~dst; N Z, V 0, C 1" (x res)
  (lognot x)
  n (sign-of sz res) z (zero-p res) v 0 c 1)

(defunary (inc incb) "INC(B) dst: dst <- dst + 1; N Z V, C kept" (x res)
  (+ x 1)
  n (sign-of sz res) z (zero-p res) v (b2i (= res (ash 1 (1- sz)))))

(defunary (dec decb) "DEC(B) dst: dst <- dst - 1; N Z V, C kept" (x res)
  (- x 1)
  n (sign-of sz res) z (zero-p res) v (b2i (= res (1- (ash 1 (1- sz))))))

(defunary (neg negb) "NEG(B) dst: dst <- -dst; N Z V C (C 0 for 0)" (x res)
  (- x)
  n (sign-of sz res) z (zero-p res) v (b2i (= res (ash 1 (1- sz)))) c (b2i (/= res 0)))

(defunary (adc adcb) "ADC(B) dst: dst <- dst + C; N Z V C" (x res)
  (+ x (reg-field psw c))
  n (sign-of sz res) z (zero-p res)
  v (b2i (and (= (reg-field psw c) 1) (= res (ash 1 (1- sz)))))
  c (b2i (and (= (reg-field psw c) 1) (= res 0))))

(defunary (sbc sbcb) "SBC(B) dst: dst <- dst - C; N Z V C" (x res)
  (- x (reg-field psw c))
  n (sign-of sz res) z (zero-p res)
  v (b2i (and (= (reg-field psw c) 1) (= res (1- (ash 1 (1- sz))))))
  c (b2i (and (= (reg-field psw c) 1) (= res (1- (ash 1 sz))))))

(defpdp11* (tst tstb) (:doc "TST(B) dst: N Z, V C 0")
  (with-operand (d dd sz)
    (let ((x (loc-read sz d)))
      (set-reg-fields psw n (sign-of sz x) z (zero-p x) v 0 c 0))))

;; the shifts and rotates: C the bit shifted out, V = N xor C after the operation
(defunary (ror rorb) "ROR(B) dst: rotate right through C; N Z C, V = N ^ C" (x res)
  (logior (ash x -1) (ash (reg-field psw c) (1- sz)))
  n (sign-of sz res) z (zero-p res) c (bit-at x 0) v (logxor (sign-of sz res) (bit-at x 0)))

(defunary (rol rolb) "ROL(B) dst: rotate left through C; N Z C, V = N ^ C" (x res)
  (logior (ash x 1) (reg-field psw c))
  n (sign-of sz res) z (zero-p res) c (sign-of sz x) v (logxor (sign-of sz res) (sign-of sz x)))

(defunary (asr asrb) "ASR(B) dst: shift right, the sign kept; N Z C, V = N ^ C" (x res)
  (logior (ash x -1) (logand x (ash 1 (1- sz))))
  n (sign-of sz res) z (zero-p res) c (bit-at x 0) v (logxor (sign-of sz res) (bit-at x 0)))

(defunary (asl aslb) "ASL(B) dst: shift left; N Z C, V = N ^ C" (x res)
  (ash x 1)
  n (sign-of sz res) z (zero-p res) c (sign-of sz x) v (logxor (sign-of sz res) (sign-of sz x)))

(defpdp11 swab (:doc "SWAB dst: exchange the bytes; N Z of the low byte, V C 0")
  (with-operand (d dd 16)
    (let* ((x (loc-read 16 d)) (res (logior (ash (wrap 8 x) 8) (bit-field x 8 8))))
      (loc-write 16 d res)
      (set-reg-fields psw n (bit-at res 7) z (zero-p (wrap 8 res)) v 0 c 0))))

(defpdp11 sxt (:doc "SXT dst: dst <- 0 or -1 by N; Z = !N, V 0")
  (with-operand (d dd 16)
    (let ((nn (reg-field psw n)))
      (loc-write 16 d (if (= nn 1) #xFFFF 0))
      (set-reg-fields psw z (logxor nn 1) v 0))))

;; XOR's register is its source: read before the destination's address
;; but on a model with :sdsd (header)
(defmacro xor-body (s d)
  `(let ((res (logxor ,s (loc-read 16 ,d))))
     (loc-write 16 ,d res)
     (set-reg-fields psw n (sign-of 16 res) z (zero-p res) v 0)))

(defpdp11 xor (:doc "XOR R,dst: dst <- R ^ dst; N Z, V 0")
  (feature-case
    (:sdsd (with-operand (d dd 16) (let ((s (reg-n r))) (xor-body s d))))
    (t (let ((s (reg-n r))) (with-operand (d dd 16) (xor-body s d))))))
