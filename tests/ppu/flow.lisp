;; PPU branches, CR logic, SPRs, sc, loads and stores

(in-package :lps3.ppu)

(format t "loop: sum 1..10 with bdnz~%")
(let ((cpu (run-prog '((li 3 0) (li 4 10) (mtctr 4)
                       top (add 3 3 4) (addi 4 4 -1) (bdnz top)
                       (mfctr 5)))))
  (show-gprs cpu 3 4 5))

(format t "call and return, conditional branches~%")
(let ((cpu (run-prog '((li 3 5) (bl double) (bl double) (b over)
                       double (add 3 3 3) (blr)
                       over (cmpwi 3 20) (beq yes) (li 4 1) (b done)
                       yes (li 4 2)
                       done (cmpwi 1 3 21) (blt 1 less) (li 5 0) (b out)
                       less (li 5 1)
                       out (mflr 6)))))
  (show-gprs cpu 3 4 5) (format t " lr-org=~X~%" (- (gpr 6) *org*)))

(format t "bcctr, bclrl, bc with CTR and CR together~%")
(let ((cpu (run-prog '((li 3 0) (bl next) next (mflr 4) (addi 4 4 20) (mtctr 4)
                       (bctrl) (li 3 99)                 ; skipped
                       (mflr 5)                          ; lands here: lr = after bctrl
                       (li 6 3) (mtctr 6) (li 7 0)
                       again (addi 7 7 1) (cmpwi 7 2)
                       (bc 0 2 again)                    ; CTR-1 /= 0 and EQ false
                       (mfctr 8)))))
  (format t " r3=~X r4-org=~X r5-org=~X r7=~X r8=~X~%"
          (gpr 3) (- (gpr 4) *org*) (- (gpr 5) *org*) (gpr 7) (gpr 8)))

(format t "CR logical, mcrf, mtcrf/mfocrf~%")
(let ((cpu (run-prog '((li 3 1) (cmpwi 3 1) (cmpwi 1 3 2)
                       (crand 8 2 4) (cror 9 2 4) (crxor 10 2 2) (crnor 11 0 0)
                       (creqv 12 2 2) (crandc 13 2 4) (crorc 14 4 2) (crnand 15 2 2)
                       (mcrf 7 0) (mfcr 4)
                       (lis 5 #x1234) (ori 5 5 #x5678) (mtcrf #x0F 5) (mfcr 6)
                       (mfocrf 7 #x40)))))
  (show-gprs cpu 4 6 7))

(format t "sc and mftb~%")
(let ((cpu (run-prog '((li 11 22) (li 3 7) (sc 0) (mftb 4) (mftb 5) (mfspr 6 268)))))
  (show-gprs cpu 3) (format t " tb deltas ~D ~D~%" (- (gpr 5) (gpr 4)) (- (gpr 6) (gpr 5))))

(format t "illegal~%")
(let ((cpu (run-prog '((li 3 1) 0 (li 3 2)))))
  (format t " pc-org=~X r3=~X~%" (- (ppu-pc cpu) *org*) (gpr 3)))

(defvar *d* #x20000)
(format t "stores and loads are big-endian~%")
(let ((cpu (run-prog `((lis 9 2)                         ; r9 = 0x20000
                       (lis 3 #x1122) (ori 3 3 #x3344)
                       (stw 3 0 9) (lbz 4 0 9) (lbz 5 3 9) (lhz 6 2 9)
                       (li 7 -2) (sth 7 4 9) (lha 8 4 9) (lhz 10 4 9)
                       (stb 3 6 9) (lwz 11 4 9)
                       (sldi 12 3 32) (or 12 12 3) (std 12 8 9) (ld 13 8 9) (lwa 14 4 9)
                       (lwbrx 15 0 9) (li 16 8) (ldbrx 17 9 16) (lhbrx 18 0 9)
                       (stwbrx 3 9 16) (lwz 19 8 9)
                       (addi 20 9 16) (stwu 3 4 20) (lwzu 21 -4 20) (lbzux 22 20 16)))))
  (show-gprs cpu 4 5 6 8 10 11) (show-gprs cpu 13 14 15 17 18 19) (show-gprs cpu 20 21 22)
  (format t " mem ~8,'0X ~8,'0X~%" (mem-read 32 *d*) (mem-read 32 (+ *d* 4))))

(format t "multiple, string, reservations, dcbz~%")
(let ((cpu (run-prog '((lis 9 2) (addi 9 9 #x100)
                       (li 29 1) (li 30 2) (li 31 3) (stmw 29 0 9)
                       (lmw 28 -4 9)                     ; r28 = word before
                       (li 3 6) (mtxer 3) (lswx 24 0 9)  ; 6 bytes: r24, r25
                       (stswi 30 9 5)                    ; r30, r31 low bytes, 5 of them
                       (lwz 26 0 9) (lbz 27 4 9)
                       (lwarx 3 0 9) (addi 3 3 1) (stwcx. 3 0 9) (mfcr 4)
                       (stwcx. 3 0 9) (mfcr 5)           ; no reservation: fails
                       (ldarx 6 0 9) (stw 0 0 9) (stdcx. 6 0 9) (mfcr 7) ; data changed: fails
                       (li 8 #x7F) (dcbz 8 9) (ld 10 0 9) (ld 11 #x78 9)))))
  (show-gprs cpu 28 29 30 31 24 25 26 27) (show-gprs cpu 3 4 5 6 7 10 11))
