;; SPU integer instructions: lanes, carries, multiplies, shuffles, quadword
;; shifts and rotates, compares, constants

(in-package :lps3.spu)

(let ((cpu (run-spu
            '((lqr 1 va) (lqr 2 vb) (lqr 3 vctl)
              (a 4 1 2) (ah 5 1 2) (sf 6 1 2) (cg 7 1 2) (bg 8 1 2)
              (mpy 9 1 2) (mpyhhu 10 1 2) (shufb 11 1 2 3)
              (rotqbyi 12 1 3) (rotqbii 13 1 5) (rotqmbyi 14 1 -3) (shlqbyi 15 1 5)
              (ceqh 16 1 2) (cgtb 17 1 2) (selb 18 1 2 16) (fsmbi 19 #xF00F)
              (il 20 -2) (ilhu 21 #x1234) (iohl 21 #x5678) (ila 22 #x3FFFF)
              (gbb 23 17) (cwd 24 4 0) (clz 25 1) (cntb 26 1) (xsbh 27 1) (sumb 28 1 2)
              (rotmi 29 1 -4) (rotmai 30 1 -4) (shlhi 31 1 3) (roti 32 1 8)
              (il 33 1) (addx 33 1 2) (il 34 0) (sfx 34 1 2)
              (mpys 35 1 2) (mpyi 36 1 -3) (cgx 37 1 2)
              (andbi 38 1 #xF0) (xorhi 39 1 -1) (orx 40 1) (eqv 41 1 2) (andc 42 1 2)
              (rotqmbi 43 1 2) (shlqby 44 1 3) (rotqby 45 1 3) (clgt 46 1 2) (cgti 47 1 0)
              (absdb 48 1 2) (avgb 49 1 2) (gb 50 47) (fsm 51 20) (fsmh 52 22) (xswd 53 1)
              (cbx 54 24 2) (chd 55 6 0) (cdd 56 8 0)
              (stop #x123)
              (:align 16)
              va (:quad #x800000017FFFFFFF0000FFFF12345678)
              vb (:quad #xFFFFFFFF000000010001000287654321)
              vctl (:quad #x00111F1080C0E0030405060718191A1B)))))
  (loop for r from 4 to 56 do (show-regs cpu r)))
