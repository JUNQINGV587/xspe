;;;; avx512vl.lisp - x86-64 EVEX 128-bit vector forms (AVX-512VL / CD / BITALG / BW / DQ)
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.x86)

(defx86 vplzcntd.xmm.xmm/m128 "EVEX.128.66.0F38.W0 44 /r"
  ((dest :reg vec 128 :w) (src :rm vec 128 :r :mem 128))
  (:asm "VPLZCNTD xmm1, xmm2/m128") (:page "VPLZCNTD") (:vlen 128) (:cpuid :avx512cd :avx512vl)
  (setq dest (dpb (clz 32 (bit-field src 0 32)) (byte 32 0) dest))
  (setq dest (dpb (clz 32 (bit-field src 32 32)) (byte 32 32) dest))
  (setq dest (dpb (clz 32 (bit-field src 64 32)) (byte 32 64) dest))
  (setq dest (dpb (clz 32 (bit-field src 96 32)) (byte 32 96) dest)))

(defx86 vpopcntb.xmm.xmm/m128 "EVEX.128.66.0F38.W0 54 /r"
  ((dest :reg vec 128 :w) (src :rm vec 128 :r :mem 128))
  (:asm "VPOPCNTB xmm1, xmm2/m128") (:page "VPOPCNTB") (:vlen 128) (:cpuid :avx512bitalg :avx512vl)
  (setq dest (dpb (popcnt 8 (bit-field src 0 8)) (byte 8 0) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 8 8)) (byte 8 8) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 16 8)) (byte 8 16) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 24 8)) (byte 8 24) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 32 8)) (byte 8 32) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 40 8)) (byte 8 40) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 48 8)) (byte 8 48) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 56 8)) (byte 8 56) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 64 8)) (byte 8 64) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 72 8)) (byte 8 72) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 80 8)) (byte 8 80) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 88 8)) (byte 8 88) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 96 8)) (byte 8 96) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 104 8)) (byte 8 104) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 112 8)) (byte 8 112) dest))
  (setq dest (dpb (popcnt 8 (bit-field src 120 8)) (byte 8 120) dest)))

(defx86 vpmullq.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W1 40 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPMULLQ xmm1, xmm2, xmm3/m128") (:page "VPMULLQ") (:vlen 128) (:cpuid :avx512dq :avx512vl)
  (setq dest (dpb (wrap 64 (* (bit-field src1 0 64) (bit-field src2 0 64))) (byte 64 0) dest))
  (setq dest (dpb (wrap 64 (* (bit-field src1 64 64) (bit-field src2 64 64))) (byte 64 64) dest)))

(defx86 vprolvd.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W0 15 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPROLVD xmm1, xmm2, xmm3/m128") (:page "VPROLVD") (:vlen 128) (:cpuid :avx512f :avx512vl)
  (setq dest (dpb (rotl 32 (bit-field src1 0 32) (logand (bit-field src2 0 32) 31)) (byte 32 0) dest))
  (setq dest (dpb (rotl 32 (bit-field src1 32 32) (logand (bit-field src2 32 32) 31)) (byte 32 32) dest))
  (setq dest (dpb (rotl 32 (bit-field src1 64 32) (logand (bit-field src2 64 32) 31)) (byte 32 64) dest))
  (setq dest (dpb (rotl 32 (bit-field src1 96 32) (logand (bit-field src2 96 32) 31)) (byte 32 96) dest)))

(defx86 vpsllvd.xmm.xmm.xmm/m128 "VEX.128.66.0F38.W0 47 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSLLVD xmm1, xmm2, xmm3/m128") (:page "VPSLLVD") (:vlen 128) (:cpuid :avx2)
  (setq dest (dpb (if (> (bit-field src2 0 32) 31) 0 (wrap 32 (ash (bit-field src1 0 32) (bit-field src2 0 32)))) (byte 32 0) dest))
  (setq dest (dpb (if (> (bit-field src2 32 32) 31) 0 (wrap 32 (ash (bit-field src1 32 32) (bit-field src2 32 32)))) (byte 32 32) dest))
  (setq dest (dpb (if (> (bit-field src2 64 32) 31) 0 (wrap 32 (ash (bit-field src1 64 32) (bit-field src2 64 32)))) (byte 32 64) dest))
  (setq dest (dpb (if (> (bit-field src2 96 32) 31) 0 (wrap 32 (ash (bit-field src1 96 32) (bit-field src2 96 32)))) (byte 32 96) dest)))

;; The SDM's text for this form reads "64THEN" (tools/sdmgen leaves the form unread) and its second ELSE clears
;; DEST[127:96]: the lane is 64 bits, cleared whole, as VPSRLVQ's text and the doubleword forms have it.
(defx86 vpsllvq.xmm.xmm.xmm/m128 "VEX.128.66.0F38.W1 47 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSLLVQ xmm1, xmm2, xmm3/m128") (:page "VPSLLVW/VPSLLVD/VPSLLVQ") (:vlen 128) (:cpuid :avx2)
  (setq dest (dpb (if (> (bit-field src2 0 64) 63) 0 (wrap 64 (ash (bit-field src1 0 64) (bit-field src2 0 64)))) (byte 64 0) dest))
  (setq dest (dpb (if (> (bit-field src2 64 64) 63) 0 (wrap 64 (ash (bit-field src1 64 64) (bit-field src2 64 64)))) (byte 64 64) dest)))

;; The SDM's form, read by tools/sdmgen, keeps its counts in local variables, which no lane map is found through:
;; the same operation, each lane its own.
(defx86 vpsrlvq.xmm.xmm.xmm/m128 "VEX.128.66.0F38.W1 45 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSRLVQ xmm1, xmm2, xmm3/m128") (:page "VPSRLVW/VPSRLVD/VPSRLVQ") (:vlen 128) (:cpuid :avx2)
  (setq dest (dpb (if (> (bit-field src2 0 64) 63) 0 (wrap 64 (ash (bit-field src1 0 64) (- (bit-field src2 0 64))))) (byte 64 0) dest))
  (setq dest (dpb (if (> (bit-field src2 64 64) 63) 0 (wrap 64 (ash (bit-field src1 64 64) (- (bit-field src2 64 64))))) (byte 64 64) dest)))

(defx86 vpsrlvd.xmm.xmm.xmm/m128 "VEX.128.66.0F38.W0 45 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSRLVD xmm1, xmm2, xmm3/m128") (:page "VPSRLVD") (:vlen 128) (:cpuid :avx2)
  (setq dest (dpb (if (> (bit-field src2 0 32) 31) 0 (wrap 32 (ash (bit-field src1 0 32) (- (bit-field src2 0 32))))) (byte 32 0) dest))
  (setq dest (dpb (if (> (bit-field src2 32 32) 31) 0 (wrap 32 (ash (bit-field src1 32 32) (- (bit-field src2 32 32))))) (byte 32 32) dest))
  (setq dest (dpb (if (> (bit-field src2 64 32) 31) 0 (wrap 32 (ash (bit-field src1 64 32) (- (bit-field src2 64 32))))) (byte 32 64) dest))
  (setq dest (dpb (if (> (bit-field src2 96 32) 31) 0 (wrap 32 (ash (bit-field src1 96 32) (- (bit-field src2 96 32))))) (byte 32 96) dest)))

(defx86 vpsravd.xmm.xmm.xmm/m128 "VEX.128.66.0F38.W0 46 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSRAVD xmm1, xmm2, xmm3/m128") (:page "VPSRAVD") (:vlen 128) (:cpuid :avx2)
  (setq dest (dpb (wrap 32 (ash (sext 32 (bit-field src1 0 32)) (- (if (> (bit-field src2 0 32) 31) 32 (bit-field src2 0 32))))) (byte 32 0) dest))
  (setq dest (dpb (wrap 32 (ash (sext 32 (bit-field src1 32 32)) (- (if (> (bit-field src2 32 32) 31) 32 (bit-field src2 32 32))))) (byte 32 32) dest))
  (setq dest (dpb (wrap 32 (ash (sext 32 (bit-field src1 64 32)) (- (if (> (bit-field src2 64 32) 31) 32 (bit-field src2 64 32))))) (byte 32 64) dest))
  (setq dest (dpb (wrap 32 (ash (sext 32 (bit-field src1 96 32)) (- (if (> (bit-field src2 96 32) 31) 32 (bit-field src2 96 32))))) (byte 32 96) dest)))

(defx86 vpsllvw.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W1 12 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSLLVW xmm1, xmm2, xmm3/m128") (:page "VPSLLVW") (:vlen 128) (:cpuid :avx512bw :avx512vl)
  (setq dest (dpb (if (> (bit-field src2 0 16) 15) 0 (wrap 16 (ash (bit-field src1 0 16) (bit-field src2 0 16)))) (byte 16 0) dest))
  (setq dest (dpb (if (> (bit-field src2 16 16) 15) 0 (wrap 16 (ash (bit-field src1 16 16) (bit-field src2 16 16)))) (byte 16 16) dest))
  (setq dest (dpb (if (> (bit-field src2 32 16) 15) 0 (wrap 16 (ash (bit-field src1 32 16) (bit-field src2 32 16)))) (byte 16 32) dest))
  (setq dest (dpb (if (> (bit-field src2 48 16) 15) 0 (wrap 16 (ash (bit-field src1 48 16) (bit-field src2 48 16)))) (byte 16 48) dest))
  (setq dest (dpb (if (> (bit-field src2 64 16) 15) 0 (wrap 16 (ash (bit-field src1 64 16) (bit-field src2 64 16)))) (byte 16 64) dest))
  (setq dest (dpb (if (> (bit-field src2 80 16) 15) 0 (wrap 16 (ash (bit-field src1 80 16) (bit-field src2 80 16)))) (byte 16 80) dest))
  (setq dest (dpb (if (> (bit-field src2 96 16) 15) 0 (wrap 16 (ash (bit-field src1 96 16) (bit-field src2 96 16)))) (byte 16 96) dest))
  (setq dest (dpb (if (> (bit-field src2 112 16) 15) 0 (wrap 16 (ash (bit-field src1 112 16) (bit-field src2 112 16)))) (byte 16 112) dest)))

(defx86 vpsrlvw.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W1 10 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSRLVW xmm1, xmm2, xmm3/m128") (:page "VPSRLVW") (:vlen 128) (:cpuid :avx512bw :avx512vl)
  (setq dest (dpb (if (> (bit-field src2 0 16) 15) 0 (wrap 16 (ash (bit-field src1 0 16) (- (bit-field src2 0 16))))) (byte 16 0) dest))
  (setq dest (dpb (if (> (bit-field src2 16 16) 15) 0 (wrap 16 (ash (bit-field src1 16 16) (- (bit-field src2 16 16))))) (byte 16 16) dest))
  (setq dest (dpb (if (> (bit-field src2 32 16) 15) 0 (wrap 16 (ash (bit-field src1 32 16) (- (bit-field src2 32 16))))) (byte 16 32) dest))
  (setq dest (dpb (if (> (bit-field src2 48 16) 15) 0 (wrap 16 (ash (bit-field src1 48 16) (- (bit-field src2 48 16))))) (byte 16 48) dest))
  (setq dest (dpb (if (> (bit-field src2 64 16) 15) 0 (wrap 16 (ash (bit-field src1 64 16) (- (bit-field src2 64 16))))) (byte 16 64) dest))
  (setq dest (dpb (if (> (bit-field src2 80 16) 15) 0 (wrap 16 (ash (bit-field src1 80 16) (- (bit-field src2 80 16))))) (byte 16 80) dest))
  (setq dest (dpb (if (> (bit-field src2 96 16) 15) 0 (wrap 16 (ash (bit-field src1 96 16) (- (bit-field src2 96 16))))) (byte 16 96) dest))
  (setq dest (dpb (if (> (bit-field src2 112 16) 15) 0 (wrap 16 (ash (bit-field src1 112 16) (- (bit-field src2 112 16))))) (byte 16 112) dest)))

(defx86 vpsravw.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W1 11 /r"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSRAVW xmm1, xmm2, xmm3/m128") (:page "VPSRAVW") (:vlen 128) (:cpuid :avx512bw :avx512vl)
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 0 16)) (- (if (> (bit-field src2 0 16) 15) 16 (bit-field src2 0 16))))) (byte 16 0) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 16 16)) (- (if (> (bit-field src2 16 16) 15) 16 (bit-field src2 16 16))))) (byte 16 16) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 32 16)) (- (if (> (bit-field src2 32 16) 15) 16 (bit-field src2 32 16))))) (byte 16 32) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 48 16)) (- (if (> (bit-field src2 48 16) 15) 16 (bit-field src2 48 16))))) (byte 16 48) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 64 16)) (- (if (> (bit-field src2 64 16) 15) 16 (bit-field src2 64 16))))) (byte 16 64) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 80 16)) (- (if (> (bit-field src2 80 16) 15) 16 (bit-field src2 80 16))))) (byte 16 80) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 96 16)) (- (if (> (bit-field src2 96 16) 15) 16 (bit-field src2 96 16))))) (byte 16 96) dest))
  (setq dest (dpb (wrap 16 (ash (sext 16 (bit-field src1 112 16)) (- (if (> (bit-field src2 112 16) 15) 16 (bit-field src2 112 16))))) (byte 16 112) dest)))

(defx86 vpermi2b.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W0 75 /r"
  ((dest :reg vec 128 :rw) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPERMI2B xmm1, xmm2, xmm3/m128") (:page "VPERMI2B") (:vlen 128) (:cpuid :avx512vbmi :avx512vl)
  (let ((idx dest) (b 0) (pos 0))
    (setq b (ldb (byte 8 0) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 0) dest))
    (setq b (ldb (byte 8 8) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 8) dest))
    (setq b (ldb (byte 8 16) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 16) dest))
    (setq b (ldb (byte 8 24) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 24) dest))
    (setq b (ldb (byte 8 32) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 32) dest))
    (setq b (ldb (byte 8 40) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 40) dest))
    (setq b (ldb (byte 8 48) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 48) dest))
    (setq b (ldb (byte 8 56) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 56) dest))
    (setq b (ldb (byte 8 64) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 64) dest))
    (setq b (ldb (byte 8 72) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 72) dest))
    (setq b (ldb (byte 8 80) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 80) dest))
    (setq b (ldb (byte 8 88) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 88) dest))
    (setq b (ldb (byte 8 96) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 96) dest))
    (setq b (ldb (byte 8 104) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 104) dest))
    (setq b (ldb (byte 8 112) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 112) dest))
    (setq b (ldb (byte 8 120) idx) pos (logand b 15)
          dest (dpb (if (= (logand b 16) 16) (ldb (byte 8 (* 8 pos)) src2) (ldb (byte 8 (* 8 pos)) src1)) (byte 8 120) dest))))

;; bit h of the result is bit ((dest_h << 2) | (src1_h << 1) | src2_h) of imm8, for every bit h: as the
;; OR of imm8's set bits' minterms ([SDM] VPTERNLOGD)
(defx86 vpternlogd.xmm.xmm.xmm/m128.imm8 "EVEX.128.66.0F3A.W0 25 /r ib"
  ((dest :reg vec 128 :rw) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128) (src3 :imm imm 8 :r))
  (:asm "VPTERNLOGD xmm1, xmm2, xmm3/m128, imm8") (:page "VPTERNLOGD") (:vlen 128) (:cpuid :avx512f :avx512vl)
  (let ((a dest) (b src1) (c src2)
        (na (wrap 128 (lognot dest))) (nb (wrap 128 (lognot src1))) (nc (wrap 128 (lognot src2))))
    (setq dest (logior (if (= (bit-at src3 0) 1) (logand na nb nc) 0)
                       (if (= (bit-at src3 1) 1) (logand na nb c) 0)
                       (if (= (bit-at src3 2) 1) (logand na b nc) 0)
                       (if (= (bit-at src3 3) 1) (logand na b c) 0)
                       (if (= (bit-at src3 4) 1) (logand a nb nc) 0)
                       (if (= (bit-at src3 5) 1) (logand a nb c) 0)
                       (if (= (bit-at src3 6) 1) (logand a b nc) 0)
                       (if (= (bit-at src3 7) 1) (logand a b c) 0)))))
