;;;; alu.lisp - the SuperH integer instructions: arithmetic, logic, compare, shift, multiply, divide step, MAC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SH1SH2PM] 6, [SH4SM] 9 *(unverified)*: each instruction's operation
;;;; as the manuals' C description gives it; the behaviour as MAME's
;;;; interpreter [MAME] sh.cpp (BSD-3-Clause) runs it, which the comments
;;;; cite where a choice is made. Immediates: #imm of ADD, CMP/EQ and MOV
;;;; is sign-extended, of AND, OR, XOR, TST zero-extended.

(in-package :isa.sh)

;;; ---- add, subtract, negate ----------------------------------------------------------

(defsh add.m.n (:doc "ADD Rm,Rn")
  (set-reg r n (wrap 32 (+ (reg r n) (reg r m)))))

(defsh add.i.n (:doc "ADD #imm,Rn")
  (set-reg r n (wrap 32 (+ (reg r n) (sext 8 i)))))

(defsh addc.m.n (:doc "ADDC Rm,Rn: Rn + Rm + T, the carry to T")
  (let ((a (reg r n)) (b (reg r m)) (c (tbit)))
    (set-reg r n (wrap 32 (+ a b c)))
    (set-tbit (carry-out 32 a b c))))

(defsh addv.m.n (:doc "ADDV Rm,Rn: Rn + Rm, the signed overflow to T")
  (let ((a (reg r n)) (b (reg r m)))
    (set-reg r n (wrap 32 (+ a b)))
    (set-tbit (add-overflow 32 a b))))

(defsh sub.m.n (:doc "SUB Rm,Rn")
  (set-reg r n (wrap 32 (- (reg r n) (reg r m)))))

(defsh subc.m.n (:doc "SUBC Rm,Rn: Rn - Rm - T, the borrow to T")
  (let ((a (reg r n)) (b (reg r m)) (c (tbit)))
    (set-reg r n (wrap 32 (- a b c)))
    (set-tbit (borrow-out 32 a b c))))

(defsh subv.m.n (:doc "SUBV Rm,Rn: Rn - Rm, the signed underflow to T")
  (let ((a (reg r n)) (b (reg r m)))
    (set-reg r n (wrap 32 (- a b)))
    (set-tbit (sub-overflow 32 a b))))

(defsh neg.m.n (:doc "NEG Rm,Rn: 0 - Rm")
  (set-reg r n (wrap 32 (- (reg r m)))))

(defsh negc.m.n (:doc "NEGC Rm,Rn: 0 - Rm - T, the borrow to T")
  (let ((b (reg r m)) (c (tbit)))
    (set-reg r n (wrap 32 (- 0 b c)))
    (set-tbit (borrow-out 32 0 b c))))

(defsh dt.n (:doc "DT Rn: Rn - 1, T when the result is 0")
  (let ((v (wrap 32 (- (reg r n) 1))))
    (set-reg r n v)
    (set-tbit (b2i (= v 0)))))

;;; ---- logic -------------------------------------------------------------------------

(defsh and.m.n (:doc "AND Rm,Rn") (set-reg r n (logand (reg r n) (reg r m))))
(defsh or.m.n (:doc "OR Rm,Rn") (set-reg r n (logior (reg r n) (reg r m))))
(defsh xor.m.n (:doc "XOR Rm,Rn") (set-reg r n (logxor (reg r n) (reg r m))))
(defsh not.m.n (:doc "NOT Rm,Rn") (set-reg r n (wrap 32 (lognot (reg r m)))))
(defsh tst.m.n (:doc "TST Rm,Rn: T when Rn AND Rm is 0")
  (set-tbit (b2i (= (logand (reg r n) (reg r m)) 0))))

(defsh and.i.r0 (:doc "AND #imm,R0") (set-reg r 0 (logand (reg r 0) i)))
(defsh or.i.r0 (:doc "OR #imm,R0") (set-reg r 0 (logior (reg r 0) i)))
(defsh xor.i.r0 (:doc "XOR #imm,R0") (set-reg r 0 (logxor (reg r 0) i)))
(defsh tst.i.r0 (:doc "TST #imm,R0") (set-tbit (b2i (= (logand (reg r 0) i) 0))))

;; the byte at GBR + R0, read, changed and written back
(defsh and.b.i.r0gbr (:doc "AND.B #imm,@(R0,GBR)")
  (let* ((a (wrap 32 (+ (reg gbr) (reg r 0)))) (v (rd 8 a)))
    (wr 8 a (logand v i))))
(defsh or.b.i.r0gbr (:doc "OR.B #imm,@(R0,GBR)")
  (let* ((a (wrap 32 (+ (reg gbr) (reg r 0)))) (v (rd 8 a)))
    (wr 8 a (logior v i))))
(defsh xor.b.i.r0gbr (:doc "XOR.B #imm,@(R0,GBR)")
  (let* ((a (wrap 32 (+ (reg gbr) (reg r 0)))) (v (rd 8 a)))
    (wr 8 a (logxor v i))))
(defsh tst.b.i.r0gbr (:doc "TST.B #imm,@(R0,GBR)")
  (let ((v (rd 8 (wrap 32 (+ (reg gbr) (reg r 0))))))
    (set-tbit (b2i (= (logand v i) 0)))))

(defsh tas.b.atn (:doc "TAS.B @Rn: T when the byte is 0, then its bit 7 set")
  (let* ((a (reg r n)) (v (rd 8 a)))
    (wr 8 a (logior v #x80))
    (set-tbit (b2i (= v 0)))))

;;; ---- compare -----------------------------------------------------------------------

(defsh cmp-eq.m.n (:doc "CMP/EQ Rm,Rn") (set-tbit (b2i (= (reg r n) (reg r m)))))
(defsh cmp-eq.i.r0 (:doc "CMP/EQ #imm,R0")
  (set-tbit (b2i (= (reg r 0) (wrap 32 (sext 8 i))))))
(defsh cmp-ge.m.n (:doc "CMP/GE Rm,Rn: Rn >= Rm, signed")
  (set-tbit (b2i (>= (sext 32 (reg r n)) (sext 32 (reg r m))))))
(defsh cmp-gt.m.n (:doc "CMP/GT Rm,Rn: Rn > Rm, signed")
  (set-tbit (b2i (> (sext 32 (reg r n)) (sext 32 (reg r m))))))
(defsh cmp-hi.m.n (:doc "CMP/HI Rm,Rn: Rn > Rm, unsigned")
  (set-tbit (b2i (> (reg r n) (reg r m)))))
(defsh cmp-hs.m.n (:doc "CMP/HS Rm,Rn: Rn >= Rm, unsigned")
  (set-tbit (b2i (>= (reg r n) (reg r m)))))
(defsh cmp-pl.n (:doc "CMP/PL Rn: Rn > 0, signed")
  (set-tbit (b2i (> (sext 32 (reg r n)) 0))))
(defsh cmp-pz.n (:doc "CMP/PZ Rn: Rn >= 0, signed")
  (set-tbit (b2i (>= (sext 32 (reg r n)) 0))))
(defsh cmp-str.m.n (:doc "CMP/STR Rm,Rn: T when a byte of Rn equals the byte of Rm at its place")
  (let ((x (logxor (reg r n) (reg r m))))
    (set-tbit (b2i (or (= (bit-field x 0 8) 0) (= (bit-field x 8 8) 0)
                       (= (bit-field x 16 8) 0) (= (bit-field x 24 8) 0))))))

;;; ---- T, S, MAC ---------------------------------------------------------------------

(defsh clrt (:doc "CLRT") (set-tbit 0))
(defsh sett (:doc "SETT") (set-tbit 1))
(defsh clrs (:doc "CLRS") (set-reg-field sr sbit 0))
(defsh sets (:doc "SETS") (set-reg-field sr sbit 1))
(defsh movt.n (:doc "MOVT Rn: T into Rn") (set-reg r n (tbit)))
(defsh clrmac (:doc "CLRMAC") (set-reg mach 0) (set-reg macl 0))
(defsh nop (:doc "NOP") nil)

;;; ---- extend, swap, extract ---------------------------------------------------------

(defsh exts.b.m.n (:doc "EXTS.B Rm,Rn") (set-reg r n (wrap 32 (sext 8 (wrap 8 (reg r m))))))
(defsh exts.w.m.n (:doc "EXTS.W Rm,Rn") (set-reg r n (wrap 32 (sext 16 (wrap 16 (reg r m))))))
(defsh extu.b.m.n (:doc "EXTU.B Rm,Rn") (set-reg r n (wrap 8 (reg r m))))
(defsh extu.w.m.n (:doc "EXTU.W Rm,Rn") (set-reg r n (wrap 16 (reg r m))))
(defsh swap.b.m.n (:doc "SWAP.B Rm,Rn: the two low bytes exchanged, the high half kept")
  (let ((v (reg r m)))
    (set-reg r n (logior (ash (bit-field v 16 16) 16) (ash (bit-field v 0 8) 8) (bit-field v 8 8)))))
(defsh swap.w.m.n (:doc "SWAP.W Rm,Rn: the halves exchanged")
  (set-reg r n (rotl 32 (reg r m) 16)))
(defsh xtrct.m.n (:doc "XTRCT Rm,Rn: the middle 32 bits of Rm:Rn")
  (set-reg r n (logior (ash (bit-field (reg r m) 0 16) 16) (bit-field (reg r n) 16 16))))

;;; ---- shifts and rotates ------------------------------------------------------------

(defsh shll.n (:doc "SHLL Rn: T the bit out")
  (let ((v (reg r n))) (set-reg r n (wrap 32 (ash v 1))) (set-tbit (bit-at v 31))))
(defsh shal.n (:doc "SHAL Rn: as SHLL")
  (let ((v (reg r n))) (set-reg r n (wrap 32 (ash v 1))) (set-tbit (bit-at v 31))))
(defsh shlr.n (:doc "SHLR Rn")
  (let ((v (reg r n))) (set-reg r n (ash v -1)) (set-tbit (bit-at v 0))))
(defsh shar.n (:doc "SHAR Rn: arithmetic")
  (let ((v (reg r n))) (set-reg r n (wrap 32 (ash (sext 32 v) -1))) (set-tbit (bit-at v 0))))
(defsh rotl.n (:doc "ROTL Rn")
  (let ((v (reg r n))) (set-reg r n (rotl 32 v 1)) (set-tbit (bit-at v 31))))
(defsh rotr.n (:doc "ROTR Rn")
  (let ((v (reg r n))) (set-reg r n (rotr 32 v 1)) (set-tbit (bit-at v 0))))
(defsh rotcl.n (:doc "ROTCL Rn: through T")
  (let ((v (reg r n)) (c (tbit)))
    (set-reg r n (wrap 32 (logior (ash v 1) c))) (set-tbit (bit-at v 31))))
(defsh rotcr.n (:doc "ROTCR Rn: through T")
  (let ((v (reg r n)) (c (tbit)))
    (set-reg r n (logior (ash c 31) (ash v -1))) (set-tbit (bit-at v 0))))

(defsh shll2.n (:doc "SHLL2 Rn") (set-reg r n (wrap 32 (ash (reg r n) 2))))
(defsh shll8.n (:doc "SHLL8 Rn") (set-reg r n (wrap 32 (ash (reg r n) 8))))
(defsh shll16.n (:doc "SHLL16 Rn") (set-reg r n (wrap 32 (ash (reg r n) 16))))
(defsh shlr2.n (:doc "SHLR2 Rn") (set-reg r n (ash (reg r n) -2)))
(defsh shlr8.n (:doc "SHLR8 Rn") (set-reg r n (ash (reg r n) -8)))
(defsh shlr16.n (:doc "SHLR16 Rn") (set-reg r n (ash (reg r n) -16)))

;; SHAD and SHLD (level 3 and 4): Rm >= 0 shifts left by Rm[4:0]; a
;; negative Rm shifts right by 32 - Rm[4:0], and by 32 (all sign bits or
;; zeros) when Rm[4:0] is 0 [SH4SM] "SHAD", [MAME] sh4.cpp SHAD/SHLD
(defsh shad.m.n (:doc "SHAD Rm,Rn: dynamic arithmetic shift")
  (let ((s (reg r m)) (v (reg r n)))
    (set-reg r n (if (= (bit-at s 31) 0)
                     (wrap 32 (ash v (wrap 5 s)))
                     (wrap 32 (ash (sext 32 v) (- (wrap 5 s) 32)))))))
(defsh shld.m.n (:doc "SHLD Rm,Rn: dynamic logical shift")
  (let ((s (reg r m)) (v (reg r n)))
    (set-reg r n (if (= (bit-at s 31) 0)
                     (wrap 32 (ash v (wrap 5 s)))
                     (ash v (- (wrap 5 s) 32))))))

;;; ---- multiply ----------------------------------------------------------------------

(defsh mul.l.m.n (:doc "MUL.L Rm,Rn: the low 32 bits of the product to MACL")
  (set-reg macl (wrap 32 (* (reg r n) (reg r m)))))
(defsh muls.w.m.n (:doc "MULS.W Rm,Rn: the signed 16 x 16 product to MACL")
  (set-reg macl (wrap 32 (* (sext 16 (wrap 16 (reg r n))) (sext 16 (wrap 16 (reg r m)))))))
(defsh mulu.w.m.n (:doc "MULU.W Rm,Rn: the unsigned 16 x 16 product to MACL")
  (set-reg macl (* (wrap 16 (reg r n)) (wrap 16 (reg r m)))))

;; the 64-bit MACH:MACL and its write
(defmacro mac64 () `(logior (ash (reg mach) 32) (reg macl)))
(defmacro set-mac64 (v)
  (let ((g (gensym "V")))
    `(let ((,g ,v)) (set-reg mach (bit-field ,g 32 32)) (set-reg macl (bit-field ,g 0 32)))))

(defsh dmuls.l.m.n (:doc "DMULS.L Rm,Rn: the signed 64-bit product to MACH:MACL")
  (set-mac64 (wrap 64 (* (sext 32 (reg r n)) (sext 32 (reg r m))))))
(defsh dmulu.l.m.n (:doc "DMULU.L Rm,Rn: the unsigned 64-bit product to MACH:MACL")
  (set-mac64 (* (reg r n) (reg r m))))

;; MAC.W @Rm+,@Rn+: the signed product of the words at Rn and Rm (read in
;; that order) added to MACH:MACL; with S = 1 to MACL alone, saturated to
;; 32 bits, an overflow setting MACH's bit 0 [SH1SH2PM] "MAC.W", [MAME]
;; sh.cpp MAC_W. Rn and Rm advance by 2 (by 4 when they are one register).
(defsh mac.w.pim.pin (:doc "MAC.W @Rm+,@Rn+")
  (let* ((an (reg r n)) (am (if (= n m) (wrap 32 (+ an 2)) (reg r m)))
         (vn (rd 16 an)) (vm (rd 16 am))
         (p (* (sext 16 vn) (sext 16 vm))))
    (set-reg r n (wrap 32 (+ an 2)))
    (set-reg r m (wrap 32 (+ am 2)))
    (if (= (reg-field sr sbit) 1)
        (let ((s (+ (sext 32 (reg macl)) p)))
          (if (= (sats-p 32 s) 1)
              (progn (set-reg macl (wrap 32 (sats 32 s))) (set-reg mach (logior (reg mach) 1)))
              (set-reg macl (wrap 32 s))))
        (set-mac64 (wrap 64 (+ (mac64) p))))))

;; MAC.L @Rm+,@Rn+: the signed 64-bit product of the longwords added to
;; MACH:MACL; with S = 1 the sum saturated to 48 bits [SH1SH2PM]
;; "MAC.L", [MAME] sh.cpp MAC_L
(defsh mac.l.pim.pin (:doc "MAC.L @Rm+,@Rn+")
  (let* ((an (reg r n)) (am (if (= n m) (wrap 32 (+ an 4)) (reg r m)))
         (vn (rd 32 an)) (vm (rd 32 am))
         (s (+ (sext 64 (mac64)) (* (sext 32 vn) (sext 32 vm)))))
    (set-reg r n (wrap 32 (+ an 4)))
    (set-reg r m (wrap 32 (+ am 4)))
    (if (= (reg-field sr sbit) 1)
        (set-mac64 (wrap 64 (sats 48 s)))
        (set-mac64 (wrap 64 s)))))

;;; ---- division step -----------------------------------------------------------------
;;;
;;; DIV0S and DIV0U set up Q, M and T; DIV1 makes one step of a
;;; non-restoring division [SH1SH2PM] "DIV1". The step, as [MAME] sh.cpp's
;;; DIV1 tables reduce: the old Q kept, Q <- Rn's bit 31, Rn <- Rn << 1 | T;
;;; when the old Q equals M, Rn <- Rn - Rm, else Rn <- Rn + Rm; then Q <- Q
;;; xor M xor the borrow (or carry) out of bit 31, and T <- (Q = M).

(defsh div0s.m.n (:doc "DIV0S Rm,Rn: Q = Rn's sign, M = Rm's, T = Q xor M")
  (let ((q (bit-at (reg r n) 31)) (mb (bit-at (reg r m) 31)))
    (set-reg-fields sr qbit q mbit mb tbit (logxor q mb))))

(defsh div0u (:doc "DIV0U: M = Q = T = 0")
  (set-reg-fields sr qbit 0 mbit 0 tbit 0))

(defsh div1.m.n (:doc "DIV1 Rm,Rn: one step of a division")
  (let* ((a (reg r n)) (b (reg r m)) (oq (reg-field sr qbit)) (mb (reg-field sr mbit))
         (tmp (wrap 32 (logior (ash a 1) (tbit))))
         (sub (= oq mb))
         (res (if sub (wrap 32 (- tmp b)) (wrap 32 (+ tmp b))))
         (out (if sub (borrow-out 32 tmp b) (carry-out 32 tmp b)))
         (q (logxor (bit-at a 31) mb out)))
    (set-reg r n res)
    (set-reg-fields sr qbit q tbit (b2i (= q mb)))))
