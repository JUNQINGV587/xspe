;;;; mips4k.lisp - the VR4300's own integer instructions: its multiplier and divider, the 64-bit ones, LL/SC, the COP2 latch.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translated from [AETHER64] src/cpu/interp.c (exec_special, exec_ll,
;;;; exec_sc, the COP2 case of interp_execute), checked against [MIPSIV]
;;;; (DMULT DDIV LL SC LLD SCD) and [VR4300UM]. Every DEFMIPS here is the
;;;; VR4300's only. What MIPS I and III give it otherwise is mips1.lisp's
;;;; and mips3.lisp's, with the VR4300's sra/srav (mips1.lisp SRA-SOURCE),
;;;; and its 64-bit operations reserved in 32-bit user mode (OP64).
;;;;
;;;; The multiplier and divider: MULT and DIV are meant for sign-extended
;;;; words. With other register contents the VR4300 multiplies all 64 bits
;;;; of rs by rt sign-extended from bit 34, and divides rs sign-extended from
;;;; bit 31 by rt sign-extended from bit 34 ([AETHER64] interp.c, measured
;;;; on a console; "when bits 63 and 31 of the divisor differ the console's
;;;; quotient is something else again, which nobody has explained yet": not
;;;; described, a counted gap: DIV then gives [AETHER64]'s values and the
;;;; kit says so one time, vrdefs.lisp). Division by zero raises nothing:
;;;; LO is 1 for a negative dividend, else all ones, and HI the dividend.
;;;; Their cycles (5, 8, 37, 69) are not described.
;;;;
;;;; The VR4300 has no coprocessor 2, but with Status.CU2 set its move
;;;; instructions read and write one 64-bit latch (mips-cop2l), whatever
;;;; register they name; its other COP2 encodings are reserved (RI, Cause.CE
;;;; 2), and so are LWC2/SWC2/LDC2/SDC2 (RI, CE 0). Every one is first a
;;;; coprocessor unusable exception without CU2.
;;;;
;;;; Not described (no game uses them): the cycles of the multiplier and
;;;; divider, and of any instruction.

(in-package :isa.mips)

;;; ---- multiply and divide -----------------------------------------------------------

;; MULT: LO <- sign_extend(p31..0), HI <- sign_extend(p63..32), p = GPR[rs]
;; * sign_extend35(GPR[rt]) modulo 2^64 ([AETHER64] interp.c)
(defmips mult (:only :vr4300) (:asm "mult" rs rt) (:doc "Multiply Word")
  (let ((p (wrap 64 (* (reg gpr rs) (sext 35 (reg gpr rt))))))
    (set-reg lo (reg32 p))
    (set-reg hi (reg32 (ash p -32)))))

;; DIV: n = sign_extend32(GPR[rs]), d = sign_extend35(GPR[rt]); the
;; quotient truncated toward zero, the remainder of the dividend's sign,
;; each sign-extended from 32 bits (-2^31 / -1 gives LO -2^31, HI 0)
(defmips div (:only :vr4300) (:asm "div" rs rt) (:doc "Divide Word")
  (let ((n (sext 32 (reg gpr rs))) (d (sext 35 (reg gpr rt))))
    (unless (= (bit-at (reg gpr rt) 63) (bit-at (reg gpr rt) 31))
      (vr4300-gap cpu +vr-gap-div-sign+))
    (if (= d 0)
        (progn (set-reg lo (if (< n 0) 1 #xFFFFFFFFFFFFFFFF))
               (set-reg hi (reg32 n)))
        (let ((q (truncate n d)))
          (set-reg lo (reg32 q))
          (set-reg hi (reg32 (- n (* q d))))))))

;; DMULT, DMULTU: "prod <- GPR[rs] * GPR[rt]; LO <- prod63..0; HI <- prod127..64"
(defmips dmult (:only :vr4300) (:asm "dmult" rs rt) (:doc "Doubleword Multiply")
  (op64
    (let ((p (* (sext 64 (reg gpr rs)) (sext 64 (reg gpr rt)))))
      (set-reg lo (wrap 64 p))
      (set-reg hi (wrap 64 (ash p -64))))))

(defmips dmultu (:only :vr4300) (:asm "dmultu" rs rt) (:doc "Doubleword Multiply Unsigned")
  (op64
    (let ((p (* (reg gpr rs) (reg gpr rt))))
      (set-reg lo (wrap 64 p))
      (set-reg hi (wrap 64 (ash p -64))))))

;; DDIV, DDIVU: "LO <- GPR[rs] div GPR[rt]; HI <- GPR[rs] mod GPR[rt]";
;; by zero as DIV; -2^63 / -1 gives LO -2^63, HI 0 ([AETHER64] interp.c)
(defmips ddiv (:only :vr4300) (:asm "ddiv" rs rt) (:doc "Doubleword Divide")
  (op64
    (let ((n (sext 64 (reg gpr rs))) (d (sext 64 (reg gpr rt))))
      (cond ((= d 0)
             (set-reg lo (if (< n 0) 1 #xFFFFFFFFFFFFFFFF))
             (set-reg hi (reg gpr rs)))
            ((and (= n (- (ash 1 63))) (= d -1))
             (set-reg lo (reg gpr rs))
             (set-reg hi 0))
            (t (let ((q (truncate n d)))
                 (set-reg lo (wrap 64 q))
                 (set-reg hi (wrap 64 (- n (* q d))))))))))

(defmips ddivu (:only :vr4300) (:asm "ddivu" rs rt) (:doc "Doubleword Divide Unsigned")
  (op64
    (let ((n (reg gpr rs)) (d (reg gpr rt)))
      (if (= d 0)
          (progn (set-reg lo #xFFFFFFFFFFFFFFFF) (set-reg hi n))
          (let ((q (truncate n d)))
            (set-reg lo q)
            (set-reg hi (- n (* q d))))))))

;;; ---- load linked, store conditional ([AETHER64] exec_ll, exec_sc) ------------------
;;; LL records the physical address in LLAddr (bits 35..4 of it: LLAddr is
;;; the address shifted right 4) and sets the link; ERET clears it; SC
;;; stores only while the link is set and leaves 1 in rt for a store, 0
;;; otherwise. The VR4300 is alone on its bus: nothing else breaks the link.

(defmips ll (:only :vr4300) (:asm "ll" rt (simm imm) rs) (:doc "Load Linked Word")
  (with-vaddr (a (vaddr rs imm) :load 4)
    (set-reg gpr rt (reg32 (mem 32 a)))
    (setf (aref (mips-cop0w cpu) 17) (ash a -4) (mips-llbit cpu) 1)))

(defmips lld (:only :vr4300) (:asm "lld" rt (simm imm) rs) (:doc "Load Linked Doubleword")
  (op64
    (with-vaddr (a (vaddr rs imm) :load 8)
      (set-reg gpr rt (mem 64 a))
      (setf (aref (mips-cop0w cpu) 17) (ash a -4) (mips-llbit cpu) 1))))

;; SC without the link still checks the alignment (AdES), not the page
(defmips sc (:only :vr4300) (:asm "sc" rt (simm imm) rs) (:doc "Store Conditional Word")
  (if (= (mips-llbit cpu) 1)
      (with-vaddr (a (vaddr rs imm) :store 4)
        (set-mem 32 a (reg gpr rt))
        (set-reg gpr rt 1))
      (let ((va (vaddr rs imm)))
        (if (/= (wrap 2 va) 0)
            (vr4300-address-error cpu va 1)
            (set-reg gpr rt 0)))))

(defmips scd (:only :vr4300) (:asm "scd" rt (simm imm) rs) (:doc "Store Conditional Doubleword")
  (op64
    (if (= (mips-llbit cpu) 1)
        (with-vaddr (a (vaddr rs imm) :store 8)
          (set-mem 64 a (reg gpr rt))
          (set-reg gpr rt 1))
        (let ((va (vaddr rs imm)))
          (if (/= (wrap 3 va) 0)
              (vr4300-address-error cpu va 1)
              (set-reg gpr rt 0))))))

;;; ---- coprocessor 2: the latch ([AETHER64] interp.c, case 0x12) ---------------------
;;; Decoded by the rs field alone, as COP0 (cop0r4k.lisp): the moves do not
;;; decode bits 10..0, and every other rs value without CO (3 and 7, which
;;; would be DCFC2 and DCTC2, 8 the branches, 9 to 15) is reserved with
;;; Cause.CE 2 (C2RSV below; [N64SYSTEMTEST] cop_unusable "COP2Usable
;;; (DCFC2)": a coprocessor unusable exception without CU2, else RI, CE
;;; 2). binutils' entries require bits 10..0 zero; these replace them.

(defmipsenc mfc2 "01001000000 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:wr-1 :rd-c2 :lc))
(defmipsenc dmfc2 "01001000001 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:wr-1 :rd-c2 :lc))
(defmipsenc cfc2 "01001000010 rt:5 rd:5 ..........." :in (:vr4300) :args "t,g" :pinfo (:wr-1 :rd-c2 :lc))
(defmipsenc mtc2 "01001000100 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:rd-1 :wr-c2 :wr-cc :cm))
(defmipsenc dmtc2 "01001000101 rt:5 rd:5 ..........." :in (:vr4300) :args "t,G" :pinfo (:rd-1 :wr-c2 :wr-cc :cm))
(defmipsenc ctc2 "01001000110 rt:5 rd:5 ..........." :in (:vr4300) :args "t,g" :pinfo (:rd-1 :wr-cc :cm))
;; every COP2 word without CO that no entry above or BC2 decodes
(defmipsenc c2rsv "0100100 ........................." :in (:vr4300) :args "" :pinfo nil)

(defmips mfc2 (:only :vr4300) (:asm "mfc2" rt rd) (:doc "Move Word from Coprocessor 2 (the latch)")
  (with-cop 2 (set-reg gpr rt (reg32 (mips-cop2l cpu)))))
(defmips cfc2 (:only :vr4300) (:asm "cfc2" rt rd) (:doc "Move Control Word from Coprocessor 2 (the latch)")
  (with-cop 2 (set-reg gpr rt (reg32 (mips-cop2l cpu)))))
(defmips dmfc2 (:only :vr4300) (:asm "dmfc2" rt rd) (:doc "Doubleword Move from Coprocessor 2 (the latch)")
  (with-cop 2 (set-reg gpr rt (mips-cop2l cpu))))
(defmips mtc2 (:only :vr4300) (:asm "mtc2" rt rd) (:doc "Move Word to Coprocessor 2 (the latch)")
  (with-cop 2 (setf (mips-cop2l cpu) (reg gpr rt))))
(defmips ctc2 (:only :vr4300) (:asm "ctc2" rt rd) (:doc "Move Control Word to Coprocessor 2 (the latch)")
  (with-cop 2 (setf (mips-cop2l cpu) (reg gpr rt))))
(defmips dmtc2 (:only :vr4300) (:asm "dmtc2" rt rd) (:doc "Doubleword Move to Coprocessor 2 (the latch)")
  (with-cop 2 (setf (mips-cop2l cpu) (reg gpr rt))))

;; the rest of COP2: reserved, with Cause.CE 2 (mips-ce, cop0r4k.lisp)
(defmacro cop2-reserved ()
  '(with-cop 2 (progn (setf (mips-ce cpu) 2) (raise :illegal))))
(defmips bc2f (:only :vr4300) (:asm "bc2f" (b-rel offset)) (:doc "Branch on Coprocessor 2 False (reserved)")
  (cop2-reserved))
(defmips bc2t (:only :vr4300) (:asm "bc2t" (b-rel offset)) (:doc "Branch on Coprocessor 2 True (reserved)")
  (cop2-reserved))
(defmips bc2fl (:only :vr4300) (:asm "bc2fl" (b-rel offset)) (:doc "Branch on Coprocessor 2 False Likely (reserved)")
  (cop2-reserved))
(defmips bc2tl (:only :vr4300) (:asm "bc2tl" (b-rel offset)) (:doc "Branch on Coprocessor 2 True Likely (reserved)")
  (cop2-reserved))
(defmips c2 (:only :vr4300) (:asm "c2" cofun) (:doc "Coprocessor 2 Operation (reserved)")
  (cop2-reserved))
(defmips c2rsv (:only :vr4300) (:asm "c2rsv") (:doc "a reserved COP2 rs value (DCFC2, DCTC2 ...)")
  (cop2-reserved))

;; LWC2, SWC2, LDC2, SDC2: reserved (CE 0) when CU2 is set
(defmips lwc2 (:only :vr4300) (:asm "lwc2" rt (simm imm) rs) (:doc "Load Word to Coprocessor 2 (reserved)")
  (with-cop 2 (raise :illegal)))
(defmips swc2 (:only :vr4300) (:asm "swc2" rt (simm imm) rs) (:doc "Store Word from Coprocessor 2 (reserved)")
  (with-cop 2 (raise :illegal)))
(defmips ldc2 (:only :vr4300) (:asm "ldc2" rt (simm imm) rs) (:doc "Load Doubleword to Coprocessor 2 (reserved)")
  (with-cop 2 (raise :illegal)))
(defmips sdc2 (:only :vr4300) (:asm "sdc2" rt (simm imm) rs) (:doc "Store Doubleword from Coprocessor 2 (reserved)")
  (with-cop 2 (raise :illegal)))
