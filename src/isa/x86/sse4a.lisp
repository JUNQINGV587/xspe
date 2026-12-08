;;;; sse4a.lisp - x86-64 EXTRQ and INSERTQ forms (AMD's SSE4a)
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; AMD's, not in the Intel SDM, so not generated. The encodings are GNU
;;;; binutils 2.44's opcodes/i386-opc.tbl [BINUTILS] (extrq 66 0F 78 /0 ib ib
;;;; and 66 0F 79 /r, insertq F2 0F 78 /r ib ib and F2 0F 79 /r, register
;;;; operands only); the operation is Clang 19.1.7's lib/Headers/ammintrin.h
;;;; [CLANGAMM] (_mm_extracti_si64, _mm_extract_si64, _mm_inserti_si64,
;;;; _mm_insert_si64):
;;;;
;;;;   the length is bits [5:0] (0 is 64), the index of the field's least
;;;;   significant bit bits [5:0] of the other immediate, or of the source's
;;;;   bits [13:8] (EXTRQ) or [77:72] with the length at [69:64] (INSERTQ).
;;;;   EXTRQ's low quadword is the field, INSERTQ's the destination's with the
;;;;   field replaced by the source's low bits. A field past bit 63 is
;;;;   undefined there; here it is cut at bit 63.
;;;;
;;;; The upper quadword is undefined there; here it is the destination's
;;;; *unverified* (AMD's own manual, publication 26568, was not at hand).
;;;; The PS5's Zen 2 has SSE4a; a Unity game's code uses INSERTQ.

(in-package :isa.x86)

;; N the length (0 is 64), I the index, M the field's mask at I, LO the low quadword
(defx86 extrq.xmm.imm8.imm8 "66 0F 78 /0 ib ib"
  ((dest :rm vec 128 :rw) (len :imm imm 8 :r) (idx :imm imm 8 :r))
  (:asm "EXTRQ xmm1, imm8, imm8") (:page "EXTRQ") (:vlen 128) (:cpuid :sse4a)
  (let ((n 0) (i 0) (m 0))
    (setq n (logand len 63) i (logand idx 63))
    (setq m (if (= n 0) #xFFFFFFFFFFFFFFFF (- (ash 1 n) 1)))
    (setq dest (dpb (logand (ash (bit-field dest 0 64) (- i)) m) (byte 64 0) dest))))

(defx86 extrq.xmm.xmm "66 0F 79 /r"
  ((dest :reg vec 128 :rw) (src :rm vec 128 :r))
  (:asm "EXTRQ xmm1, xmm2") (:page "EXTRQ") (:vlen 128) (:cpuid :sse4a)
  (let ((n 0) (i 0) (m 0))
    (setq n (bit-field src 0 6) i (bit-field src 8 6))
    (setq m (if (= n 0) #xFFFFFFFFFFFFFFFF (- (ash 1 n) 1)))
    (setq dest (dpb (logand (ash (bit-field dest 0 64) (- i)) m) (byte 64 0) dest))))

(defx86 insertq.xmm.xmm.imm8.imm8 "F2 0F 78 /r ib ib"
  ((dest :reg vec 128 :rw) (src :rm vec 128 :r) (len :imm imm 8 :r) (idx :imm imm 8 :r))
  (:asm "INSERTQ xmm1, xmm2, imm8, imm8") (:page "INSERTQ") (:vlen 128) (:cpuid :sse4a)
  (let ((n 0) (i 0) (m 0) (lo 0))
    (setq n (logand len 63) i (logand idx 63))
    (setq m (wrap 64 (ash (if (= n 0) #xFFFFFFFFFFFFFFFF (- (ash 1 n) 1)) i)))
    (setq lo (logior (logand (bit-field dest 0 64) (logxor #xFFFFFFFFFFFFFFFF m))
                     (logand (wrap 64 (ash (bit-field src 0 64) i)) m)))
    (setq dest (dpb lo (byte 64 0) dest))))

(defx86 insertq.xmm.xmm "F2 0F 79 /r"
  ((dest :reg vec 128 :rw) (src :rm vec 128 :r))
  (:asm "INSERTQ xmm1, xmm2") (:page "INSERTQ") (:vlen 128) (:cpuid :sse4a)
  (let ((n 0) (i 0) (m 0) (lo 0))
    (setq n (bit-field src 64 6) i (bit-field src 72 6))
    (setq m (wrap 64 (ash (if (= n 0) #xFFFFFFFFFFFFFFFF (- (ash 1 n) 1)) i)))
    (setq lo (logior (logand (bit-field dest 0 64) (logxor #xFFFFFFFFFFFFFFFF m))
                     (logand (wrap 64 (ash (bit-field src 0 64) i)) m)))
    (setq dest (dpb lo (byte 64 0) dest))))
