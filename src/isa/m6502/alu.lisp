;;;; alu.lisp - the 6502 family's arithmetic: loads and flags, binary and decimal ADC and SBC per model, compares, shifts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Helpers of the operations' bodies, macros over core's vocabulary (so
;;;; that isel reads through them). The flags are fields of P (state.lisp);
;;;; an operation writes only the ones [MCS6500] appendix A lists for it.
;;;;
;;;; Decimal mode, per model ([DECIMAL], Bruce Clark's "Decimal Mode"
;;;; tutorial, appendix A, which gives the sequences each CPU follows,
;;;; valid and invalid BCD operands alike):
;;;;
;;;;   NMOS (:nmos :decimal)   ADC: A and C by sequence 1, N and V by
;;;;                           sequence 2, Z from the binary sum; SBC: A by
;;;;                           sequence 3, every flag from the binary
;;;;                           difference
;;;;   65C02 (:cmos :decimal)  ADC: A and C by sequence 1, V by sequence 2,
;;;;                           N and Z from A; SBC: A by sequence 4, C and V
;;;;                           binary, N and Z from A; one more cycle
;;;;                           (DECIMAL-CYCLE)
;;;;   2A03 (no :decimal)      D is a flag only: ADC and SBC are binary [NESDEV]

(in-package :isa.m6502)

;;; ---- loads and flags ---------------------------------------------------------------

(defmacro set-nz (v)
  "N and Z from the 8-bit value V"
  (let ((g (gensym "V")))
    `(let ((,g ,v)) (set-reg-fields p n (bit-at ,g 7) z (b2i (= ,g 0))))))

(defmacro load-r (r v)
  "register R <- V (8 bits), N and Z from it"
  (let ((g (gensym "V")))
    `(let ((,g ,v)) (set-r8 ,r ,g) (set-nz ,g))))

;; P from a byte pulled (PLP, RTI): bits 5 and 4 are no flags of the
;; register; this slot reads 1 and 0 there after a pull [SST65X02]
(defmacro set-p-pulled (v)
  `(set-reg p (logior (logand ,v #xCF) #x20)))

;; P as a push writes it: bit 5 set, bit 4 the B of BRK and PHP (1) or of an
;; interrupt (0) [64DOC] "the B flag"
(defmacro p-pushed (b)
  `(logior (logand (reg p) #xCF) #x20 ,(if (= b 1) #x10 0)))

;;; ---- addition and subtraction --------------------------------------------------------

(defmacro decimal-on ()
  "is the decimal mode in effect: D set, on a model that has it"
  `(feature-case (:decimal (= (flag d) 1)) (t nil)))

;; [DECIMAL] sequence 1 and 2: the BCD sum of A, B and C -> the unsigned
;; result before the high digit's adjustment (sequence 1's 1c, sequence 2's
;; 2c read signed), the low digit sum adjusted
(defmacro bcd-low-sum (a b c)
  `(let ((al (+ (logand ,a #xF) (logand ,b #xF) ,c)))
     (if (>= al #xA) (+ (logand (+ al 6) #xF) #x10) al)))

(defmacro adc-binary (a b c)
  (let ((r (gensym "R")))
    `(let ((,r (wrap 8 (+ ,a ,b ,c))))
       (set-reg-fields p c (carry-out 8 ,a ,b ,c) v (add-overflow 8 ,a ,b ,c)
                         n (bit-at ,r 7) z (b2i (= ,r 0)))
       (set-r8 +ra+ ,r))))

(defmacro adc-decimal (a b c)
  (let ((al (gensym "AL")) (s (gensym "S")) (ss (gensym "SS")) (r (gensym "R")))
    `(let* ((,al (bcd-low-sum ,a ,b ,c))
            (,s (+ (logand ,a #xF0) (logand ,b #xF0) ,al))                  ; 1c
            (,ss (+ (sext 8 (logand ,a #xF0)) (sext 8 (logand ,b #xF0)) ,al)) ; 2c, signed
            (,r (wrap 8 (if (>= ,s #xA0) (+ ,s #x60) ,s))))                ; 1e, 1f
       (set-reg-fields p c (b2i (>= ,s #xA0))                               ; 1g
                         v (b2i (or (< ,ss -128) (> ,ss 127))))           ; 2f
       (feature-case
         (:nmos (set-reg-fields p n (bit-at ,s 7) z (b2i (= (wrap 8 (+ ,a ,b ,c)) 0))))
         (t (set-nz ,r)))
       (set-r8 +ra+ ,r))))

;; A <- A + B + C
(defmacro adc-op (b)
  (let ((a (gensym "A")) (bb (gensym "B")) (c (gensym "C")))
    `(let ((,a (wrap 8 (reg-a))) (,bb ,b) (,c (flag c)))
       (if (decimal-on) (adc-decimal ,a ,bb ,c) (adc-binary ,a ,bb ,c)))))

(defmacro sbc-binary (a b c)
  (let ((r (gensym "R")))
    `(let ((,r (wrap 8 (- ,a ,b (- 1 ,c)))))
       (set-reg-fields p c (- 1 (borrow-out 8 ,a ,b (- 1 ,c))) v (sub-overflow 8 ,a ,b (- 1 ,c))
                         n (bit-at ,r 7) z (b2i (= ,r 0)))
       (set-r8 +ra+ ,r))))

(defmacro sbc-decimal (a b c)
  (let ((al (gensym "AL")) (s (gensym "S")) (r (gensym "R")))
    `(let ((,al (- (+ (logand ,a #xF) ,c) (logand ,b #xF) 1)))               ; 3a, 4a
       (feature-case
         (:nmos
          ;; sequence 3: the flags are the binary difference's
          (let* ((,al (if (< ,al 0) (- (logand (- ,al 6) #xF) #x10) ,al))    ; 3b
                 (,s (+ (- (logand ,a #xF0) (logand ,b #xF0)) ,al))         ; 3c
                 (,r (wrap 8 (if (< ,s 0) (- ,s #x60) ,s))))                 ; 3d, 3e
            (sbc-binary ,a ,b ,c)
            (set-r8 +ra+ ,r)))
         (t
          ;; sequence 4: C and V binary, N and Z from the result
          (let* ((,s (- (+ ,a ,c) ,b 1))                                    ; 4b
                 (,s (if (< ,s 0) (- ,s #x60) ,s))                          ; 4c
                 (,r (wrap 8 (if (< ,al 0) (- ,s 6) ,s))))                   ; 4d, 4e
            (sbc-binary ,a ,b ,c)
            (set-nz ,r)
            (set-r8 +ra+ ,r)))))))

;; A <- A - B - (1 - C)
(defmacro sbc-op (b)
  (let ((a (gensym "A")) (bb (gensym "B")) (c (gensym "C")))
    `(let ((,a (wrap 8 (reg-a))) (,bb ,b) (,c (flag c)))
       (if (decimal-on) (sbc-decimal ,a ,bb ,c) (sbc-binary ,a ,bb ,c)))))

;; the 65C02's decimal ADC and SBC take one more cycle [W65C02S] table 5-7
;; note: a read of the operand's address again [SST65X02]. An immediate
;; operand has no address of its own: [SST65X02] reads a fixed address
;; there, per part and operation, which no data sheet gives; the model's
;; :dec-imm-adc and :dec-imm-sbc hold them (a model choice, not a fact of a
;; manual). KIND: :adc or :sbc; MODE: the entry's (DEFOP's THIS-MODE).
(defmacro decimal-cycle (ea kind mode)
  `(feature-case
     (:cmos (when (decimal-on)
              (bus-rd ,(if (eq mode :imm)
                           `(model-choice ,(if (eq kind :adc) '(model-value :dec-imm-adc) '(model-value :dec-imm-sbc))
                                          "[SST65X02]: the decimal cycle of an immediate operand")
                           ea))))
     (t nil)))

;;; ---- compares, logic, shifts -----------------------------------------------------------

;; R - V: N Z from the difference, C when R >= V ([MCS6500] 7.8)
(defmacro compare (r v)
  (let ((a (gensym "R")) (b (gensym "V")))
    `(let ((,a (wrap 8 ,r)) (,b ,v))
       (set-reg-fields p c (b2i (>= ,a ,b)) n (bit-at (wrap 8 (- ,a ,b)) 7) z (b2i (= ,a ,b))))))

;; BIT: Z from A AND M, N and V are bits 7 and 6 of M ([MCS6500] 4.2.1.1)
(defmacro bit-test (v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (set-reg-fields p z (b2i (= (logand (reg-a) ,g) 0)) n (bit-at ,g 7) v (bit-at ,g 6)))))

;; the shifts and rotates of an 8-bit V: the result, C the bit shifted out,
;; N and Z from the result ([MCS6500] chapter 10)
(defmacro shift-op (kind v)
  (let ((g (gensym "V")) (r (gensym "R")))
    `(let* ((,g ,v)
            (,r ,(ecase kind
                   (:asl `(wrap 8 (ash ,g 1)))
                   (:lsr `(ash ,g -1))
                   (:rol `(wrap 8 (logior (ash ,g 1) (flag c))))
                   (:ror `(logior (ash ,g -1) (ash (flag c) 7))))))
       (set-reg-fields p c ,(if (member kind '(:asl :rol)) `(bit-at ,g 7) `(bit-at ,g 0))
                         n (bit-at ,r 7) z (b2i (= ,r 0)))
       ,r)))

;; INC, DEC of an 8-bit V: the result, N and Z
(defmacro step-op (delta v)
  (let ((r (gensym "R")))
    `(let ((,r (wrap 8 (+ ,v ,delta))))
       (set-nz ,r)
       ,r)))
