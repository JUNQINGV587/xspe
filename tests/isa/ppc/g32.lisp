;; the 32-bit model (gekko, the GameCube's 750): the integer programs of
;; int.lisp where 32-bit registers give other values, run on 32-bit
;; registers (src/isa/ppc/util.lisp's header): every result, CR0, CA, OV and
;; branch address is of the low word, and the 64-bit instructions, VMX and
;; fsqrt are not there

(in-package :isa.ppc)

(format t "model ~(~A~): xlen ~D, line ~D, timebase ~D Hz~%" (isa-model 'ppu)
        (model-prop (isa-model 'ppu) :xlen) (model-prop (isa-model 'ppu) :cache-line)
        (model-prop (isa-model 'ppu) :timebase-hz))

(format t "add/overflow/CR0~%")
(let ((cpu (run-prog '((lis 3 #x7FFF) (ori 3 3 #xFFFF)   ; r3 = 0x7FFFFFFF
                       (li 5 1)
                       (addo. 6 3 5)                     ; 0x80000000: 32-bit signed overflow, CR0 LT
                       (neg 8 5)                         ; 0xFFFFFFFF
                       (nego 9 6)                        ; neg of INT32_MIN overflows
                       (li 4 -1) (addi 10 4 2)           ; -1 + 2 = 1, not 0x100000001
                       (addis 11 3 1)))))                ; 0x7FFFFFFF + 0x10000 wraps in 32 bits
  (show-gprs cpu 3 4 6 8 9 10 11) (show-cr-xer cpu))

(format t "carry chains~%")
(let ((cpu (run-prog '((li 3 -1) (li 4 -1) (li 5 1) (li 6 0)
                       (addc 7 3 5) (adde 8 4 6)         ; 64-bit -1 + 1 = 0 in two words, carry out
                       (subfc 9 5 6) (subfe 10 6 6)      ; 0 - 1 borrow: r9 = r10 = 0xFFFFFFFF
                       (addic 11 3 1) (addze 12 6)       ; r12 = CA = 1
                       (subfic 13 5 0)                   ; 0 - 1 = 0xFFFFFFFF, CA = 0
                       (addme 14 6) (subfze 15 5)
                       (lis 16 #x8000) (addc. 17 16 16) (mfxer 18)))))  ; carry out of bit 32, CR0 EQ
  (show-gprs cpu 7 8 9 10 11 12 13 14 15) (show-gprs cpu 17 18) (show-cr-xer cpu))

(format t "multiply/divide~%")
(let ((cpu (run-prog '((lis 3 #x10) (lis 4 #x10)           ; 2^20 each
                       (mullwo 5 3 4) (mulhw 6 3 4)
                       (li 8 -3) (li 9 7)
                       (mullw 10 8 9) (mulhwu 11 8 9) (mulhw 12 8 9) (mulli 13 8 -100)
                       (divw 15 8 9) (divwu 16 8 9)
                       (li 19 0) (divwo. 20 9 19)        ; 7 / 0: 0, OV
                       (divw 21 8 19)                     ; -3 / 0: 0xFFFFFFFF (a 750's)
                       (lis 22 #x8000) (li 23 -1) (divw 24 22 23)  ; INT32_MIN / -1: 0xFFFFFFFF
                       (divwu 25 8 19)))))                ; / 0: 0
  (show-gprs cpu 5 6 10 11 12 13) (show-gprs cpu 15 16 20 21 24 25) (show-cr-xer cpu))

(format t "logical/extend/count~%")
(let ((cpu (run-prog '((li 3 #x00F0) (li 4 #x0FF0)
                       (nand 8 3 4) (nor 9 3 4) (eqv 10 3 4) (orc 12 3 4)
                       (li 13 #x80) (extsb. 14 13) (extsh 15 13) (cntlzw 16 13)))))
  (show-gprs cpu 8 9 10 12 14 15 16) (show-cr-xer cpu))

(format t "rotate~%")
(let ((cpu (run-prog '((lis 3 #x1234) (ori 3 3 #x5678)
                       (rlwinm 4 3 8 0 31)        ; rotlwi 8
                       (rlwinm 5 3 0 24 7)        ; a wrapping mask: the low word alone
                       (li 9 4) (rlwnm 10 3 9 28 3)
                       (li 11 -1) (rlwimi 11 3 16 8 15)
                       (li 12 0) (rlwimi 12 3 0 24 7)))))
  (show-gprs cpu 4 5 10 11 12))

(format t "shift~%")
(let ((cpu (run-prog '((lis 3 #x8000) (ori 3 3 1)         ; r3 = 0x80000001
                       (li 4 31) (li 5 32)
                       (sraw 12 3 4) (mfxer 13)            ; CA = 1 (ones out)
                       (sraw 14 3 5) (srawi. 15 3 0) (mfxer 16) ; srawi 0: CA = 0, CR0 LT
                       (srawi 17 3 4)))))
  (show-gprs cpu 12 13 14 15 16 17) (show-cr-xer cpu))

(format t "compare~%")
(let ((cpu (run-prog '((li 3 -1) (li 4 1)
                       (cmpw 3 4) (cmplw 1 3 4)
                       (cmpd 2 3 4)                      ; L = 1: words on the 750, -1 < 1
                       (cmpldi 3 3 5)                    ; unsigned words: 0xFFFFFFFF > 5
                       (mfcr 9)))))
  (show-gprs cpu 3 9))

(format t "loads, stores and update forms~%")
(let ((cpu (run-prog '((lis 1 2) (li 3 -32768) (sth 3 0 1)
                       (lha 4 0 1)                       ; 0xFFFF8000
                       (lhz 5 0 1)
                       (li 6 -16)                        ; 0xFFFFFFF0
                       (addi 7 1 16) (stw 3 0 7)
                       (lis 8 2) (addi 8 8 32) (li 9 -16)
                       (lwzux 10 8 9)                    ; ea 0x20010, r8 = 0x20010
                       (lis 11 #xFFFF) (ori 11 11 #xFFF0) ; r11 = 0xFFFFFFF0
                       (lwzu 12 #x20 11)))))             ; ea wraps to 0x10
  (show-gprs cpu 4 5 6 8 10 11 12))

(format t "link and branch addresses~%")
(let ((cpu (run-prog '((bl next) next (mflr 3)
                       (li 4 0) (mtctr 4) (mfctr 5)
                       (li 6 -4) (mtlr 6) (mflr 7)))))
  (show-gprs cpu 3 5 7))

(format t "not on a 32-bit model~%")
(let ((names (mapcar #'insn-name (isa-insn-list 'ppu))))
  (dolist (i '(mulld divd rldicl sld extsw cntlzd ld std ldarx stdcx. tdi fcfid fctid fsqrt fsqrts lvx vaddubm dst
               mullw divw rlwinm lwarx stwcx. fres frsqrte fsel stfiwx))
    (format t " ~(~A~) ~A" i (if (member i names) "defined" "absent"))))
(terpri)
;; ld r3,0(r1): the word decodes as no instruction
(let ((cpu (run-prog '(#xE8610000))))
  (format t " ld's word: exc ~D at ~X~%" (ppu-exc cpu) (- (ppu-pc cpu) *org*)))
