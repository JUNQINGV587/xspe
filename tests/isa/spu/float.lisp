;; SPU floating point: single precision truncation, flush to zero, extended
;; range and saturation; conversions; double precision rounding modes and
;; special values

(in-package :lps3.spu)

(let ((cpu (run-spu
            '((lqr 1 q1) (lqr 2 q2) (lqr 3 q3) (lqr 4 q4) (lqr 5 q5) (lqr 6 q6)
              (fa 10 1 2)          ; 3.0, 0, 0.1+3 truncated, denormal+1 = 1
              (fm 11 1 2)          ; 2, -1 -> words: 2.0, -1.0, 0.3 truncated, 0
              (fm 12 3 4)          ; underflow -> +0, 2^128, 2^256 saturates, -2^129
              (fa 13 3 3)          ; 2^-125, 2^129 saturates...
              (fs 14 1 1)          ; zeros are +0
              (fma 15 1 2 1)       ; a*b+c fused
              (fnms 16 1 2 1)      ; c - a*b
              (fceq 17 1 29)       ; denormal == 0
              (fcgt 18 3 1)
              (fcmgt 19 2 1)
              (frest 20 2) (frsqest 21 4)
              (cflts 22 6 0) (cflts 23 6 4) (cfltu 24 6 0)
              (csflt 25 5 0) (csflt 26 5 1) (cuflt 27 5 0)
              (lqr 30 d1) (lqr 31 d2) (lqr 32 d3) (lqr 33 fp) (lqr 43 d4)
              (dfa 34 30 31)       ; RN: 1 + 2^-60 = 1;  then RP / RZ below
              (fscrwr 33) (fscrrd 35)
              (dfa 36 30 31)       ; lane 0 RP -> 1 + ulp, lane 1 RZ
              (dfm 37 32 29)       ; inf * 0 -> NaN, denormal * 0
              (dfceq 38 30 30) (dfcgt 39 32 30) (dftsv 40 32 #x7F)
              (fesd 41 1) (frds 42 43)
              (ori 44 30 0) (dfma 44 30 30)     ; r44 = r30 * r30 + r30
              (dfnms 45 30 31)
              (stop 0)
              (:align 16)
              q1 (:quad #x3F8000003F8000003DCCCCCD00400000)
              q2 (:quad #x40000000BF800000404000003F800000)
              q3 (:quad #x008000007F8000007F800000FF800000)
              q4 (:quad #x3F0000003F8000007F80000040000000)
              q5 (:quad #x00000000FFFFFFF900000001FFFFFFFF)
              q6 (:quad #x3FC00000BFC000004F32D05E4F6E6B28)
              d1 (:quad #x3FF00000000000003FF0000000000000)
              d2 (:quad #x3C300000000000003C30000000000000)
              d3 (:quad #x7FF00000000000000000000000000001)
              d4 (:quad #x3FD55555555555553FD5555555555555)
              fp (:quad #x00000900000000000000000000000000)))))
  (loop for r from 10 to 45 do (show-regs cpu r)))
