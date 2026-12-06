;;;; alu.lisp - the DSP's arithmetic, logic, compare and shift opcodes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each opcode as [GCDSPUM] 4.8 "Alphabetical list of opcodes" gives its
;;;; operation, the flags each result sets as Dolphin's interpreter computes
;;;; them [DOLPHINDSP] DSPIntArithmetic.cpp (regs.lisp, "flags"). Where the
;;;; manual's flag table says otherwise, src/isa/gcdsp/README.md lists it
;;;; ("The manual's flags and Dolphin's") and tests/isa/gcdsp/flags.lisp
;;;; checks that list. A result is the accumulator's 40 bits; R below is it
;;;; read back sign-extended, as the flags take it.

(in-package :isa.gcdsp)

;; $acD <- A op B as 40 bits, its flags from A, B and the result (the macros take fields, so their
;; own variables are gensyms: a field may be named r)
(defmacro acc-add (d a b)
  (let ((x (gensym "A")) (y (gensym "B")) (z (gensym "R")))
    `(let* ((,x ,a) (,y ,b) (,z (sext 40 (wrap 40 (+ ,x ,y))))) (set-acc ,d ,z) (flags-add ,x ,y ,z))))
(defmacro acc-sub (d a b)
  (let ((x (gensym "A")) (y (gensym "B")) (z (gensym "R")))
    `(let* ((,x ,a) (,y ,b) (,z (sext 40 (wrap 40 (- ,x ,y))))) (set-acc ,d ,z) (flags-sub ,x ,y ,z))))
;; the flags of A - B, nothing written
(defmacro acc-cmp (a b)
  (let ((x (gensym "A")) (y (gensym "B")))
    `(let* ((,x ,a) (,y ,b)) (flags-sub ,x ,y (sext 40 (wrap 40 (- ,x ,y)))))))
;; $acD <- V, the flags of the value stored
(defmacro acc-set-flags (d v)
  (let ((z (gensym "R"))) `(let ((,z (sext 40 (wrap 40 ,v)))) (set-acc ,d ,z) (flags40 ,z))))

;; the 16-bit register $(0x18+S) (ax0.l ax1.l ax0.h ax1.h) as ADDR, SUBR, MOVR take it: in the
;; middle word, signed
(defmacro axr16 (s) `(ash (sext 16 (if (< ,s 2) (ax-l ,s) (ax-h (- ,s 2)))) 16))

;;; ---- additions and subtractions ------------------------------------------------------

(defgcdsp add (acc-add d (acc d) (acc (- 1 d))))
(defgcdsp addax (acc-add d (acc d) (axv s)))
(defgcdsp addaxl (acc-add d (acc d) (ax-l s)))
(defgcdsp addi (acc-add d (acc d) (ash (sext 16 i) 16)))
(defgcdsp addis (acc-add d (acc d) (ash (sext 8 i) 16)))
(defgcdsp addp (acc-add d (acc d) (prod)))
(defgcdsp addr (acc-add d (acc d) (axr16 s)))
(defgcdsp inc (acc-add d (acc d) 1))
(defgcdsp incm (acc-add d (acc d) #x10000))
(defgcdsp sub (acc-sub d (acc d) (acc (- 1 d))))
(defgcdsp subax (acc-sub d (acc d) (axv s)))
(defgcdsp subp (acc-sub d (acc d) (prod)))
(defgcdsp subr (acc-sub d (acc d) (axr16 s)))
(defgcdsp dec (acc-sub d (acc d) 1))
(defgcdsp decm (acc-sub d (acc d) #x10000))
(defgcdsp neg (acc-sub d 0 (acc d)))

;; the rounded product plus $axS's high word; carry from the product before rounding, no overflow
;; ([DOLPHINDSP] DSPIntMultiplier.cpp, addpaxz)
(defgcdsp addpaxz
  (let* ((old (prod)) (sum (sext 40 (wrap 40 (+ (prod-rounded) (logand (axv s) (lognot #xFFFF)))))))
    (set-acc d sum)
    (flags40 sum (b2i (> (wrap 64 old) (wrap 64 sum))) 0)))

(defgcdsp abs (let ((v (acc d))) (acc-set-flags d (if (< v 0) (- v) v))))

;;; ---- compares and tests --------------------------------------------------------------

(defgcdsp cmp (acc-cmp (acc 0) (acc 1)))
(defgcdsp cmpaxh (acc-cmp (acc s) (ash (sext 16 (ax-h r)) 16)))
(defgcdsp cmpi (acc-cmp (acc d) (ash (sext 16 i) 16)))
(defgcdsp cmpis (acc-cmp (acc d) (ash (sext 8 i) 16)))
(defgcdsp tst (flags40 (acc r)))
(defgcdsp tstaxh (flags16 (ax-h r) 0))
(defgcdsp tstprod (flags40 (sext 40 (wrap 40 (prod)))))

;;; ---- moves into an accumulator -------------------------------------------------------

(defgcdsp clr (acc-set-flags r 0))
(defgcdsp clrl (acc-set-flags r (round-mid (acc r))))
(defgcdsp mov (acc-set-flags d (acc (- 1 d))))
(defgcdsp movax (acc-set-flags d (axv s)))
(defgcdsp movr (acc-set-flags d (axr16 s)))
(defgcdsp movp (acc-set-flags d (prod)))
(defgcdsp movnp (acc-set-flags d (- (prod))))
(defgcdsp movpz (acc-set-flags d (prod-rounded)))

;;; ---- logic on the middle word --------------------------------------------------------
;;;
;;; $acD.m alone changes; Z S TB of the 16-bit result, AS of the whole
;;; accumulator ([DOLPHINDSP] andc ... ori). ANDF and ANDCF only test: LZ.

(defmacro logic-m (d v)
  (let ((m (gensym "M"))) `(let ((,m (wrap 16 ,v))) (set-acc-m ,d ,m) (flags16 ,m (acc-over-s32 ,d)))))

(defgcdsp andc (logic-m d (logand (acc-m d) (acc-m (- 1 d)))))
(defgcdsp orc (logic-m d (logior (acc-m d) (acc-m (- 1 d)))))
(defgcdsp xorc (logic-m d (logxor (acc-m d) (acc-m (- 1 d)))))
(defgcdsp not (logic-m d (logxor (acc-m d) #xFFFF)))
(defgcdsp andr (logic-m d (logand (acc-m d) (ax-h s))))
(defgcdsp orr (logic-m d (logior (acc-m d) (ax-h s))))
(defgcdsp xorr (logic-m d (logxor (acc-m d) (ax-h s))))
(defgcdsp andi (logic-m d (logand (acc-m d) i)))
(defgcdsp ori (logic-m d (logior (acc-m d) i)))
(defgcdsp xori (logic-m d (logxor (acc-m d) i)))
(defgcdsp andcf (set-reg-field sr lzbit (b2i (= (logand (acc-m d) i) i))))
(defgcdsp andf (set-reg-field sr lzbit (b2i (= (logand (acc-m d) i) 0))))

;;; ---- shifts --------------------------------------------------------------------------
;;;
;;; ASL and LSL shift left by I (0-63); ASR and LSR right by 64 - I (I 0:
;;; none), arithmetic on the signed value, logical on its 40 bits. The
;;; register-controlled ones take a signed 7-bit count from bits 6-0 of a
;;; register (bit 6 the sign, 0-63 its magnitude as 64 - n when negative):
;;; LSRN and ASRN shift $ac0 right by a positive count of $ac1.m, the
;;; others left ([DOLPHINDSP] lsl ... asrnr).

;; the signed count of a 16-bit register's bits 6-0
(defmacro shift-count (v)
  (let ((x (gensym "V")) (c (gensym "C")))
    `(let* ((,x ,v) (,c (logand ,x #x3F)))
       (cond ((= ,c 0) 0) ((= (logand ,x #x40) 0) ,c) (t (- ,c 64))))))

(defgcdsp lsl (acc-set-flags r (ash (wrap 40 (acc r)) i)))
(defgcdsp asl (acc-set-flags r (ash (acc r) i)))
(defgcdsp lsr (acc-set-flags r (if (= i 0) (wrap 40 (acc r)) (ash (wrap 40 (acc r)) (- i 64)))))
(defgcdsp asr (acc-set-flags r (if (= i 0) (acc r) (ash (acc r) (- i 64)))))
(defgcdsp lsl16 (acc-set-flags r (ash (acc r) 16)))
(defgcdsp lsr16 (acc-set-flags r (ash (wrap 40 (acc r)) -16)))
(defgcdsp asr16 (acc-set-flags r (ash (acc r) -16)))
(defgcdsp lsrn (acc-set-flags 0 (ash (wrap 40 (acc 0)) (- (shift-count (acc-m 1))))))
(defgcdsp asrn (acc-set-flags 0 (ash (acc 0) (- (shift-count (acc-m 1))))))
(defgcdsp lsrnr (acc-set-flags d (ash (wrap 40 (acc d)) (shift-count (acc-m (- 1 d))))))
(defgcdsp asrnr (acc-set-flags d (ash (acc d) (shift-count (acc-m (- 1 d))))))
(defgcdsp lsrnrx (acc-set-flags d (ash (wrap 40 (acc d)) (shift-count (ax-h s)))))
(defgcdsp asrnrx (acc-set-flags d (ash (acc d) (shift-count (ax-h s)))))
