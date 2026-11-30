;; PPU fixed-point: arithmetic edge cases, rotates, shifts, compares

(in-package :lps3.ppu)

(format t "add/overflow/CR0~%")
(let ((cpu (run-prog '((lis 3 #x7FFF) (ori 3 3 #xFFFF)   ; r3 = 0x7FFFFFFF
                       (rldicr 4 3 32 31)                ; r4 = 0x7FFFFFFF00000000
                       (oris 4 4 #xFFFF) (ori 4 4 #xFFFF) ; r4 = 0x7FFFFFFFFFFFFFFF
                       (li 5 1)
                       (addo. 6 4 5)                     ; 64-bit signed overflow
                       (add 7 3 5)                       ; 0x80000000, no 64-bit overflow
                       (neg 8 5)
                       (nego 9 6)                        ; neg of INT64_MIN overflows
                       (subf. 10 5 5)))))
  (show-gprs cpu 3 4 6 7 8 9 10) (show-cr-xer cpu))

(format t "carry chains~%")
(let ((cpu (run-prog '((li 3 -1) (li 4 -1) (li 5 1) (li 6 0)
                       (addc 7 3 5) (adde 8 4 6)         ; 128-bit -1 + 1 = 0, carry out
                       (subfc 9 5 6) (subfe 10 6 6)      ; 0 - 1 borrow: r9=-1, r10=-1
                       (addic 11 3 1) (addze 12 6)       ; r12 = CA = 1
                       (subfic 13 5 0)                   ; 0 - 1 = -1, CA = 0
                       (addme 14 6) (subfze 15 5)))))
  (show-gprs cpu 7 8 9 10 11 12 13 14 15) (show-cr-xer cpu))

(format t "multiply/divide~%")
(let ((cpu (run-prog '((lis 3 #x10) (lis 4 #x10)           ; 2^20 each
                       (mullwo 5 3 4) (mulhw 6 3 4) (mulld 7 3 4)
                       (li 8 -3) (li 9 7)
                       (mullw 10 8 9) (mulhwu 11 8 9) (mulhw 12 8 9) (mulhdu 13 8 9) (mulhd 14 8 9)
                       (divw 15 8 9) (divwu 16 8 9) (divd 17 8 9) (divdu 18 8 9)
                       (li 19 0) (divwo. 20 9 19) (mulli 21 8 -100)))))
  (show-gprs cpu 5 6 7 10 11 12 13 14) (show-gprs cpu 15 16 17 18 20 21) (show-cr-xer cpu))

(format t "logical/extend/count~%")
(let ((cpu (run-prog '((li 3 #x00F0) (li 4 #x0FF0)
                       (and 5 3 4) (or 6 3 4) (xor 7 3 4) (nand 8 3 4) (nor 9 3 4) (eqv 10 3 4)
                       (andc 11 4 3) (orc 12 3 4)
                       (li 13 #x80) (extsb 14 13) (extsh. 15 13) (cntlzw 16 13) (cntlzd 17 13)
                       (li 18 0) (cntlzw 19 18) (andi. 20 4 #xF) (andis. 21 13 1)))))
  (show-gprs cpu 5 6 7 8 9 10 11 12) (show-gprs cpu 14 15 16 17 19 20 21) (show-cr-xer cpu))

(format t "rotate~%")
(let ((cpu (run-prog '((lis 3 #x1234) (ori 3 3 #x5678)
                       (rlwinm 4 3 8 0 31)        ; rotlwi 8
                       (rlwinm 5 3 0 24 7)        ; wrapping mask, high word from the doubled rotate
                       (slwi 6 3 4) (srwi 7 3 4) (clrlwi 8 3 16)
                       (li 9 4) (rlwnm 10 3 9 28 3)
                       (li 11 -1) (rlwimi 11 3 16 8 15)
                       (sldi 12 3 36) (srdi 13 12 40) (rldic 14 3 8 16) (rotldi 15 12 4)
                       (li 16 -1) (rldimi 16 3 32 0)
                       (li 17 12) (rldcl 18 12 17 0) (rldcr 19 3 17 47)))))
  (show-gprs cpu 4 5 6 7 8 10 11) (show-gprs cpu 12 13 14 15 16 18 19))

(format t "shift~%")
(let ((cpu (run-prog '((lis 3 #x8000) (ori 3 3 1)         ; r3 = 0xFFFFFFFF80000001
                       (li 4 31) (li 5 32) (li 6 63) (li 7 64)
                       (slw 8 3 4) (slw 9 3 5) (srw 10 3 4) (srw 11 3 6)
                       (sraw 12 3 4) (mfxer 13)            ; CA = 1 (ones out)
                       (sraw 14 3 5) (srawi 15 3 0) (mfxer 16) ; srawi 0: CA = 0
                       (li 17 4) (srawi 18 17 1) (mfxer 19)
                       (sld 20 3 4) (sld 21 3 7) (srd 22 3 6) (srad 23 3 7) (mfxer 24)
                       (sradi 25 3 63) (sradi 26 3 33)))))
  (show-gprs cpu 8 9 10 11 12 13 14 15 16) (show-gprs cpu 18 19 20 21 22 23 24 25 26))

(format t "compare~%")
(let ((cpu (run-prog '((li 3 -1) (li 4 1)
                       (cmpw 3 4) (cmplw 1 3 4) (cmpwi 2 4 1) (cmpldi 3 3 5)
                       (lis 5 1) (cmpd 4 5 4) (cmplwi 5 3 #xFFFF)
                       (li 7 -1) (srdi 7 7 1) (addo 8 7 7) ; SO on
                       (cmpwi 6 4 2) (mfcr 9) (li 10 0) (mtxer 10) (cmpw 7 4 4)))))
  (show-gprs cpu 9) (show-cr-xer cpu))

(format t "trap~%")
(let ((cpu (run-prog '((li 3 5) (twi 4 3 6) (tdi 8 3 6) (li 4 6) (tw 16 3 4)))))
  (format t " pc=~X exc=~D~%" (- (ppu-pc cpu) *org*) (ppu-exc cpu)))

(format t "decode ~A ~A ~A ~A~%"
        (insn-name (nth (ppu-decode (car (ppu-assemble '((addo. 3 4 5))))) (isa-insn-list 'ppu)))
        (insn-name (nth (ppu-decode (car (ppu-assemble '((rldicr 3 4 5 6))))) (isa-insn-list 'ppu)))
        (insn-name (nth (ppu-decode (car (ppu-assemble '((blr))))) (isa-insn-list 'ppu)))
        (ppu-decode 0))
