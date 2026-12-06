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
