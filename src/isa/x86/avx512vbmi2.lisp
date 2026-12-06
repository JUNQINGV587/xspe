;;;; avx512vbmi2.lisp - x86-64 EVEX 128-bit concatenate-and-shift forms (AVX512_VBMI2 + AVX512VL)
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; From the Intel SDM 325383-093US, Vol. 2C, VPSHLD, VPSHLDV, VPSHRD and VPSHRDV (5-622 to 5-631): each
;;;; quadword lane is the high (left) or low (right) quadword of its two sources concatenated and shifted by the
;;;; count's low six bits. The write mask and the broadcast memory operand are not modelled.

(in-package :isa.x86)

(defx86 vpshldq.xmm.xmm.xmm/m128.imm8 "EVEX.128.66.0F3A.W1 71 /r ib"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128) (src3 :imm imm 8 :r))
  (:asm "VPSHLDQ xmm1, xmm2, xmm3/m128, imm8") (:page "VPSHLD") (:vlen 128) (:cpuid :avx512vbmi2 :avx512vl)
  (setq dest (dpb (bit-field (ash (logior (ash (bit-field src1 0 64) 64) (bit-field src2 0 64)) (logand src3 63)) 64 64) (byte 64 0) dest))
  (setq dest (dpb (bit-field (ash (logior (ash (bit-field src1 64 64) 64) (bit-field src2 64 64)) (logand src3 63)) 64 64) (byte 64 64) dest)))

(defx86 vpshldvq.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W1 71 /r"
  ((dest :reg vec 128 :rw) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSHLDVQ xmm1, xmm2, xmm3/m128") (:page "VPSHLDV") (:vlen 128) (:cpuid :avx512vbmi2 :avx512vl)
  (setq dest (dpb (bit-field (ash (logior (ash (bit-field dest 0 64) 64) (bit-field src1 0 64)) (logand (bit-field src2 0 64) 63)) 64 64) (byte 64 0) dest))
  (setq dest (dpb (bit-field (ash (logior (ash (bit-field dest 64 64) 64) (bit-field src1 64 64)) (logand (bit-field src2 64 64) 63)) 64 64) (byte 64 64) dest)))

(defx86 vpshrdq.xmm.xmm.xmm/m128.imm8 "EVEX.128.66.0F3A.W1 73 /r ib"
  ((dest :reg vec 128 :w) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128) (src3 :imm imm 8 :r))
  (:asm "VPSHRDQ xmm1, xmm2, xmm3/m128, imm8") (:page "VPSHRD") (:vlen 128) (:cpuid :avx512vbmi2 :avx512vl)
  (setq dest (dpb (wrap 64 (ash (logior (ash (bit-field src2 0 64) 64) (bit-field src1 0 64)) (- (logand src3 63)))) (byte 64 0) dest))
  (setq dest (dpb (wrap 64 (ash (logior (ash (bit-field src2 64 64) 64) (bit-field src1 64 64)) (- (logand src3 63)))) (byte 64 64) dest)))

(defx86 vpshrdvq.xmm.xmm.xmm/m128 "EVEX.128.66.0F38.W1 73 /r"
  ((dest :reg vec 128 :rw) (src1 :vvvv vec 128 :r) (src2 :rm vec 128 :r :mem 128))
  (:asm "VPSHRDVQ xmm1, xmm2, xmm3/m128") (:page "VPSHRDV") (:vlen 128) (:cpuid :avx512vbmi2 :avx512vl)
  (setq dest (dpb (wrap 64 (ash (logior (ash (bit-field src1 0 64) 64) (bit-field dest 0 64)) (- (logand (bit-field src2 0 64) 63)))) (byte 64 0) dest))
  (setq dest (dpb (wrap 64 (ash (logior (ash (bit-field src1 64 64) 64) (bit-field dest 64 64)) (- (logand (bit-field src2 64 64) 63)))) (byte 64 64) dest)))
