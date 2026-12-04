;;;; eis.lisp - the PDP-11's extended instruction set: MUL, DIV, ASH, ASHC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PDP11AH] 4 *(unverified: the section numbers)* "MUL" "DIV" "ASH"
;;;; "ASHC"; the condition codes and the edge cases as [SIMH] pdp11_cpu.c
;;;; computes them. R is the register field; R v 1 its odd partner: a
;;;; 32-bit operand is R (high) and R v 1 (low), so an odd R gives R:R and
;;;; takes the low half of a 32-bit result only.
;;;;
;;;; DIV's overflow (a divisor of 0, a quotient outside 16 bits): the
;;;; registers are kept and V set, with N Z C as the 11/70 and the J-11 set
;;;; them [SIMH] ("J11,11/70 compat"); the handbook leaves the registers
;;;; unpredictable. Every model here gives these values
;;;; (model-choice) *(unverified for the LSI-11 and the 11/34)*.
;;;;
;;;; ASH and ASHC take the low six bits of the source as a signed count,
;;;; -32 to 31: left by a positive count, right (arithmetic) by a negative
;;;; one. C is the last bit shifted out; V (left) that the sign changed,
;;;; that is that the exact product by 2^n does not fit; N Z of the result.

(in-package :isa.pdp11)

;; the 32-bit operand of R
(defmacro reg-pair (rn) `(logior (ash (reg r ,rn) 16) (reg-n (logior ,rn 1))))
(defmacro set-reg-pair (rn v)
  `(let ((x ,v))
     (set-reg r ,rn (bit-field x 16 16))
     (set-reg-n (logior ,rn 1) (wrap 16 x))))

;; the source word of an EIS instruction (its ss field)
(defmacro eis-source ()
  `(with-operand (l ss 16) (loc-read 16 l)))

(defpdp11 mul (:doc "MUL src,R: R:R v 1 <- R * src, signed; N Z C (C: not a 16-bit result), V 0")
  (let* ((s (eis-source)) (p (* (sext 16 (reg-n r)) (sext 16 s))))
    (set-reg-pair r p)
    (set-reg-fields psw n (b2i (< p 0)) z (b2i (= p 0)) v 0
                    c (b2i (or (> p 32767) (< p -32768))))))

(defpdp11 div (:doc "DIV src,R: R <- R:R v 1 / src, R v 1 <- the remainder, signed; N Z V C")
  (let* ((s (eis-source)) (dvd (sext 32 (reg-pair r))) (dvs (sext 16 s)))
    (cond
      ((= dvs 0) (set-reg-fields psw n (model-choice 0) z (model-choice 1) v 1 c 1))
      ((and (= dvd -2147483648) (= dvs -1))
       (set-reg-fields psw n (model-choice 0) z (model-choice 0) v 1 c (model-choice 0)))
      (t
       (let ((q (truncate dvd dvs)))
         (if (or (> q 32767) (< q -32768))
             (set-reg-fields psw n (b2i (< q 0)) z (model-choice 0) v 1 c (model-choice 0))
             (progn
               (set-reg-n r (wrap 16 q))
               (set-reg-n (logior r 1) (wrap 16 (rem dvd dvs)))
               (set-reg-fields psw n (b2i (< q 0)) z (b2i (= q 0)) v 0 c 0))))))))

;; an arithmetic shift of the W-bit signed X by the 6-bit count field K
;; (header): the result (W bits) and its V
(defmacro ash-result (w x k)
  `(let ((n (sext 6 ,k)))
     (wrap ,w (ash ,x n))))
(defmacro ash-overflow (w x k)
  `(let ((n (sext 6 ,k)))
     (if (<= n 0)
         0
         (let ((p (ash ,x n)))
           (b2i (or (> p ,(1- (ash 1 (1- w)))) (< p ,(- (ash 1 (1- w))))))))))

(defpdp11 ash (:doc "ASH src,R: R shifted by the count src<5:0>; N Z V C")
  (let* ((k (wrap 6 (eis-source))) (x (sext 16 (reg-n r))) (res (ash-result 16 x k))
         (n6 (sext 6 k)))
    (set-reg-n r res)
    (set-reg-fields psw n (bit-at res 15) z (b2i (= res 0)) v (ash-overflow 16 x k)
                    c (cond ((= n6 0) 0)
                            ((> n6 0) (logand 1 (ash x (- n6 16))))
                            (t (logand 1 (ash x (+ n6 1))))))))

(defpdp11 ashc (:doc "ASHC src,R: R:R v 1 shifted by the count src<5:0>; N Z V C")
  (let* ((k (wrap 6 (eis-source))) (x (sext 32 (reg-pair r))) (res (ash-result 32 x k))
         (n6 (sext 6 k)))
    (set-reg-pair r res)
    (set-reg-fields psw n (bit-at res 31) z (b2i (= res 0)) v (ash-overflow 32 x k)
                    c (cond ((= n6 0) 0)
                            ((> n6 0) (logand 1 (ash x (- n6 32))))
                            (t (logand 1 (ash x (+ n6 1))))))))
