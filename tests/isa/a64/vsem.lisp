;; A64 SIMD, FP, crypto, CRC32 and the other integer instructions on
;; sample values (branch a64-simd). Each case is a word that llvm-mc (LLVM
;; 19.1.7, --triple=aarch64 -mattr=+neon,+crypto,+crc -show-encoding) gave
;; for the assembly in its label, decoded by the description and run once.
;; The values are the Arm ARM's rules worked out by hand, FRECPE's from the
;; manual's RecipEstimate, the CRCs the polynomials' published check
;; values of "123456789" ([CRCCAT]), the AES round [FIPS197]'s Appendix B.
;; tests/isa/a64/qemu (a64_qemu_simd, a64_qemu_vec) runs every group
;; against qemu-aarch64 as well.
(in-package :isa.a64)

(defvar *fails* 0)
(defvar *cpu* (make-a64))

(defun want (what got expected)
  (format t "~36A ~32,'0X~:[  WRONG, want ~32,'0X~;~]~%" what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun x (n) (aref (a64-x *cpu*) n))
(defun setx (n v) (setf (aref (a64-x *cpu*) n) v))
(defun v (n) (aref (a64-v *cpu*) n))
(defun setv (n val) (setf (aref (a64-v *cpu*) n) val))
(defun fpsr () (a64-fpsr *cpu*))
;; a 128-bit value from its bytes, byte 0 first
(defun bytes (&rest bs) (let ((r 0)) (loop for b in bs for i from 0 do (setq r (logior r (ash b (* 8 i))))) r))
;; X repeated through 128 bits as WIDTH-bit lanes
(defun lanes (width x) (let ((r 0)) (dotimes (i (floor 128 width) r) (setq r (logior r (ash x (* width i)))))))

;; WORD must decode as NAME; run it, FPSR cleared first
(defun run-word (word name)
  (let ((i (a64-decode word)))
    (unless (= i (insn-index (find name (isa-insns (find-isa 'a64)) :key #'insn-name)))
      (format t "~8,'0X does not decode as ~A~%" word name)
      (incf *fails*)))
  (setf (a64-exc *cpu*) 0 (a64-fpsr *cpu*) 0)
  (a64-execute *cpu* word))

;;; ---- integer ------------------------------------------------------------------------------
;; add v0.16b, v1.16b, v2.16b: each byte wraps
(setv 1 (lanes 8 #xFF)) (setv 2 (lanes 8 2))
(run-word #x4E228420 'add-advsimd-single-simd) (want "add v0.16b, v1.16b, v2.16b" (v 0) (lanes 8 1))
;; add v0.8b, v1.8b, v2.8b: a 64-bit result clears the top half
(setv 0 (lanes 8 #xEE))
(run-word #x0E228420 'add-advsimd-single-simd) (want "add v0.8b, v1.8b, v2.8b" (v 0) #x0101010101010101)
;; sqadd v0.8h: 7FFF + 1 saturates, FPSR.QC
(setv 1 (lanes 16 #x7FFF)) (setv 2 (lanes 16 1))
(run-word #x4E620C20 'sqadd-advsimd-saturating-simd) (want "sqadd v0.8h, v1.8h, v2.8h" (v 0) (lanes 16 #x7FFF))
(want "  fpsr" (fpsr) #x08000000)
;; uqsub v0.4s: 1 - 2 saturates to 0
(setv 1 (lanes 32 1)) (setv 2 (lanes 32 2))
(run-word #x6EA22C20 'uqsub-advsimd-saturating-simd) (want "uqsub v0.4s, v1.4s, v2.4s" (v 0) 0)
(want "  fpsr" (fpsr) #x08000000)
;; sshl v0.2d: -8 by -2 is -2; 1 by 64 is 0 (the low byte of each element)
(setv 1 (logior (ash 1 64) #xFFFFFFFFFFFFFFF8)) (setv 2 (logior (ash #x40 64) #xFE))
(run-word #x4EE24420 'sshl-advsimd-shift-simd) (want "sshl v0.2d, v1.2d, v2.2d" (v 0) #xFFFFFFFFFFFFFFFE)
;; urshl v0.4s: 5 by -1, rounded: 3
(setv 1 (lanes 32 5)) (setv 2 (lanes 32 #xFF))
(run-word #x6EA25420 'urshl-advsimd-shift-simd) (want "urshl v0.4s, v1.4s, v2.4s" (v 0) (lanes 32 3))
;; cnt v0.16b
(setv 1 (bytes #xFF 0 0 0 0 0 0 0 1 3 7 #xF #x1F #x3F #x7F #xFF))
(run-word #x4E205820 'cnt-advsimd) (want "cnt v0.16b, v1.16b" (v 0) (bytes 8 0 0 0 0 0 0 0 1 2 3 4 5 6 7 8))
;; rev64 v0.4s: the words of each doubleword swapped
(setv 1 #x44444444333333332222222211111111)
(run-word #x4EA00820 'rev64-advsimd) (want "rev64 v0.4s, v1.4s" (v 0) #x33333333444444441111111122222222)
;; tbl v0.16b, {v1.16b}, v2.16b: index 16 is past the table: 0
(setv 1 (bytes #x10 #x11 #x12 #x13 #x14 #x15 #x16 #x17 #x18 #x19 #x1A #x1B #x1C #x1D #x1E #x1F))
(setv 2 (bytes #x0F #x10))
(run-word #x4E020020 'tbl-advsimd) (want "tbl v0.16b, {v1.16b}, v2.16b" (v 0) (logior (logandc2 (lanes 8 #x10) #xFFFF) #x1F))
;; ext v0.16b, v1.16b, v2.16b, #15: byte 15 of v1, then bytes 0-14 of v2
(setv 1 (ash #xAA 120)) (setv 2 #x0F0E0D0C0B0A09080706050403020100)
(run-word #x6E027820 'ext-advsimd) (want "ext v0.16b, v1.16b, v2.16b, #15" (v 0) #x0E0D0C0B0A09080706050403020100AA)
;; umov x0, v1.d[1]
(setv 1 #x112233445566778899AABBCCDDEEFF00)
(run-word #x4E183C20 'umov-advsimd) (want "umov x0, v1.d[1]" (x 0) #x1122334455667788)
;; dup v0.8h, w1
(setx 1 #x12345678)
(run-word #x4E020C20 'dup-advsimd-gen) (want "dup v0.8h, w1" (v 0) (lanes 16 #x5678))
;; zip1 v0.16b: the low halves interleaved
(setv 1 #x1F1E1D1C1B1A19181716151413121110) (setv 2 #x2F2E2D2C2B2A29282726252423222120)
(run-word #x4E023820 'zip1-advsimd) (want "zip1 v0.16b, v1.16b, v2.16b" (v 0) #x27172616251524142313221221112010)
;; addv b0, v1.16b: 16 x 0x11 = 0x110, its low byte
(setv 1 (lanes 8 #x11))
(run-word #x4E31B820 'addv-advsimd) (want "addv b0, v1.16b" (v 0) #x10)
;; sshr v0.4s, v1.4s, #32: the sign
(setv 1 #x7FFFFFFF800000007FFFFFFF80000000)
(run-word #x4F200420 'sshr-advsimd-right-simd) (want "sshr v0.4s, v1.4s, #32" (v 0) #x00000000FFFFFFFF00000000FFFFFFFF)
;; sqrdmulh v0.8h, v1.8h, v2.h[7]: -1 x -1 saturates (QC); 0.5 x -1 is -0.5
(setv 1 (logior (logandc2 (lanes 16 #x4000) #xFFFF) #x8000))
(setv 2 (ash #x8000 112))
(run-word #x4F72D820 'sqrdmulh-advsimd-elt-high-simd)
(want "sqrdmulh v0.8h, v1.8h, v2.h[7]" (v 0) (logior (logandc2 (lanes 16 #xC000) #xFFFF) #x7FFF))
(want "  fpsr" (fpsr) #x08000000)
;; mul v0.4s, v1.4s, v2.s[3]
(setv 1 #xFFFFFFFF000000030000000200000001) (setv 2 (ash 3 96))
(run-word #x4FA28820 'mul-advsimd-elt) (want "mul v0.4s, v1.4s, v2.s[3]" (v 0) #xFFFFFFFD000000090000000600000003)
;; ushll2 v0.2d, v1.4s, #4: the top words widened, shifted
(setv 1 #x00000010FFFFFFFF1234567812345678)
(run-word #x6F24A420 'ushll-advsimd) (want "ushll2 v0.2d, v1.4s, #4" (v 0) #x00000000000001000000000FFFFFFFF0)
;; sqxtun b0, h1: 0x123 saturates to 0xFF (QC)
(setv 1 #x0123)
(run-word #x7E212820 'sqxtun-advsimd) (want "sqxtun b0, h1" (v 0) #xFF)
(want "  fpsr" (fpsr) #x08000000)
;; movi v0.4s, #0x12, msl #8: ones shifted in
(a64-execute *cpu* #x4F00C640) (want "movi v0.4s, #0x12, msl #8" (v 0) (lanes 32 #x12FF))
;; pmull v0.1q, v1.1d, v2.1d: (x^63 + 1)(x + 1)
(setv 1 #x8000000000000001) (setv 2 3)
(run-word #x0EE2E020 'pmull-advsimd) (want "pmull v0.1q, v1.1d, v2.1d" (v 0) #x18000000000000003)

;;; ---- floating point -----------------------------------------------------------------------
;; fadd v0.4s: 1 + 2
(setf (a64-fpcr *cpu*) 0)
(setv 1 (lanes 32 #x3F800000)) (setv 2 (lanes 32 #x40000000))
(run-word #x4E22D420 'fadd-advsimd) (want "fadd v0.4s, v1.4s, v2.4s" (v 0) (lanes 32 #x40400000))
;; frecpe s0, s1: of 1.0, 511/512 (RecipEstimate of 256: (2^19 / 513 + 1) / 2 = 511)
(setv 1 #x3F800000)
(run-word #x5EA1D820 'frecpe-advsimd) (want "frecpe s0, s1" (v 0) #x3F7F8000)
;; fcvtxn s0, d1: 1 + 2^-30 toward zero is 1.0, inexact: the last bit set
(setv 1 #x3FF0000004000000)
(run-word #x7E616820 'fcvtxn-advsimd) (want "fcvtxn s0, d1" (v 0) #x3F800001)
(want "  fpsr" (fpsr) #x10)
;; fmaxnm v0.2d: a quiet NaN against 1.0 is 1.0; 2.0 against -inf
(setv 1 #x40000000000000007FF8000000000000) (setv 2 #xFFF00000000000003FF0000000000000)
(run-word #x4E62C420 'fmaxnm-advsimd) (want "fmaxnm v0.2d, v1.2d, v2.2d" (v 0) #x40000000000000003FF0000000000000)
(want "  fpsr" (fpsr) 0)

;;; ---- CRC32, AES, SHA-1, PMULL --------------------------------------------------------------
;; the CRC of "123456789": from all ones, a byte at a time, inverted at the
;; end: CRC-32's check value CBF43926, CRC-32C's E3069283
(flet ((crc (word name)
         (setx 0 #xFFFFFFFF)
         (loop for ch across "123456789" do (setx 1 (char-code ch)) (run-word word name))
         (logxor (x 0) #xFFFFFFFF)))
  (want "crc32b over \"123456789\"" (crc #x1AC14000 'crc32-32) #xCBF43926)
  (want "crc32cb over \"123456789\"" (crc #x1AC15000 'crc32c-32) #xE3069283))
;; aese v0.16b, v1.16b and aesmc v0.16b, v0.16b: FIPS-197 Appendix B's
;; first round: the input and the first round key, then after ShiftRows
;; (and SubBytes), then after MixColumns
(setv 0 (bytes #x32 #x43 #xF6 #xA8 #x88 #x5A #x30 #x8D #x31 #x31 #x98 #xA2 #xE0 #x37 #x07 #x34))
(setv 1 (bytes #x2B #x7E #x15 #x16 #x28 #xAE #xD2 #xA6 #xAB #xF7 #x15 #x88 #x09 #xCF #x4F #x3C))
(run-word #x4E284820 'aese-advsimd)
(want "aese v0.16b, v1.16b" (v 0) (bytes #xD4 #xBF #x5D #x30 #xE0 #xB4 #x52 #xAE #xB8 #x41 #x11 #xF1 #x1E #x27 #x98 #xE5))
(run-word #x4E286800 'aesmc-advsimd)
(want "aesmc v0.16b, v0.16b" (v 0) (bytes #x04 #x66 #x81 #xE5 #xE0 #xCB #x19 #x9A #x48 #xF8 #xD3 #x7A #x28 #x06 #x26 #x4C))
;; sha1h s0, s1: ROL(1, 30)
(setv 1 (logior (ash 1 64) 1))
(run-word #x5E280820 'sha1h-advsimd) (want "sha1h s0, s1" (v 0) #x40000000)

;;; ---- the other integer instructions ---------------------------------------------------------------
;; adc x0, x1, x2 with C: FFFF...FF + 0 + 1 wraps to 0
(setf (a64-nzcv *cpu*) #b0010) (setx 1 #xFFFFFFFFFFFFFFFF) (setx 2 0)
(run-word #x9A020020 'adc-64) (want "adc x0, x1, x2 (C 1)" (x 0) 0)
;; sbcs w0, w1, w2 without C: 5 - 5 - 1 = -1: N, a borrow
(setf (a64-nzcv *cpu*) 0) (setx 1 5) (setx 2 5)
(run-word #x7A020020 'sbcs-32) (want "sbcs w0, w1, w2 (C 0)" (x 0) #xFFFFFFFF)
(want "  nzcv" (a64-nzcv *cpu*) #b1000)
;; rbit x0, x1; rev16 w0, w1; smsubl x0, w1, w2, x3
(setx 1 1) (run-word #xDAC00020 'rbit-int-64) (want "rbit x0, x1" (x 0) #x8000000000000000)
(setx 1 #x11223344) (run-word #x5AC00420 'rev16-int-32) (want "rev16 w0, w1" (x 0) #x22114433)
(setx 1 #xFFFFFFFE) (setx 2 3) (setx 3 10)
(run-word #x9B228C20 'smsubl) (want "smsubl x0, w1, w2, x3: 10 - (-2 * 3)" (x 0) 16)

;;; ---- FEAT_RDM and FEAT_DotProd (the a78c model): llvm-mc (LLVM 23.1.5) -mattr=+rdm,+dotprod ----
;; The values from the Arm ARM's pseudocode (execute_..._mul_int_doubling_accum,
;; _element_mul_acc_high, _mul_int_dotp, _element_dotp) worked out by a Python model
;; of it apart from the description; each case also checked by hand where its
;; label says why.
(defconstant +v1h+ #x7FFF80001234FFFF0001400080007FFF)
(defconstant +v2h+ #x80007FFF5678FFFFFFFF200080007FFF)
(defconstant +v0h+ #x7FFF0001FEDC80000000010000007FFF)
(defconstant +v1s+ #x40000000000000018000000080000000)
(defconstant +v2s+ #xC0000000FFFFFFFF8000000080000000)
(defconstant +v0s+ #x00000000000000007FFFFFFF80000000)
(defconstant +v18+ #x7FFFFFFF22222222C000000011111111)
;; sqrdmlah v0.8h: lane 0 7FFF + 7FFF x 7FFF saturates (QC); lane 2
;; #x100 + 2 x #x4000 x #x2000 / 2^16 = #x1100
(setv 0 +v0h+) (setv 1 +v1h+) (setv 2 +v2h+)
(run-word #x6E428420 'sqrdmlah-advsimd-vec-accum-simd)
(want "sqrdmlah v0.8h, v1.8h, v2.8h" (v 0) #x000080020B288000000011007FFF7FFF)
(want "  fpsr" (fpsr) #x08000000)
;; sqrdmlah v0.4s: lane 0 -2^63 + 2^63 = 0; lane 1 saturates; lane 2 -2 rounds
;; to 0; lane 3 2^30 x -2^30 gives -2^29
(setv 0 +v0s+) (setv 1 +v1s+) (setv 2 +v2s+)
(run-word #x6E828420 'sqrdmlah-advsimd-vec-accum-simd)
(want "sqrdmlah v0.4s, v1.4s, v2.4s" (v 0) #xE0000000000000007FFFFFFF00000000)
(want "  fpsr" (fpsr) #x08000000)
;; sqrdmlsh v0.4h: a 64-bit result clears the top half; no lane saturates
(setv 0 +v0h+) (setv 1 +v1h+) (setv 2 +v2h+)
(run-word #x2E428C20 'sqrdmlsh-advsimd-vec-accum-simd)
(want "sqrdmlsh v0.4h, v1.4h, v2.4h" (v 0) #x00000000000000000000F10080000001)
(want "  fpsr" (fpsr) 0)
;; the scalar forms: element 0 only, the rest of the register cleared
(setv 0 +v0h+)
(run-word #x7E428420 'sqrdmlah-advsimd-vec) (want "sqrdmlah h0, h1, h2" (v 0) #x7FFF)
(want "  fpsr" (fpsr) #x08000000)
(setv 0 +v0s+) (setv 1 +v1s+) (setv 2 +v2s+)
(run-word #x7E828C20 'sqrdmlsh-advsimd-vec) (want "sqrdmlsh s0, s1, s2" (v 0) #x80000000)
(want "  fpsr" (fpsr) #x08000000)
;; by element: Vm's element H:L:M (16 bits) or H:L with Rm M:Rm (32 bits)
(setv 0 +v0h+) (setv 1 +v1h+) (setv 2 +v2h+)
(run-word #x6F72D820 'sqrdmlah-advsimd-elt-high-simd)
(want "sqrdmlah v0.8h, v1.8h, v2.h[7]" (v 0) #x00007FFFECA88001FFFFC1007FFF0000)
(want "  fpsr" (fpsr) #x08000000)
(setv 0 +v0s+) (setv 1 +v1s+) (setv 18 +v18+)
(run-word #x2FB2F820 'sqrdmlsh-advsimd-elt-high-simd)
(want "sqrdmlsh v0.2s, v1.2s, v18.s[3]" (v 0) #x00000000000000007FFFFFFFFFFFFFFF)
(want "  fpsr" (fpsr) #x08000000)
;; -2^63 + 2 x -2^31 x -2^30 = -2^62: -2^30
(setv 0 +v0s+)
(run-word #x7FB2D020 'sqrdmlah-advsimd-elt) (want "sqrdmlah s0, s1, v18.s[1]" (v 0) #xC0000000)
(want "  fpsr" (fpsr) 0)
(setv 0 +v0h+) (setv 1 +v1h+) (setv 15 #x00000000800000000000000000000000)
(run-word #x7F5FF820 'sqrdmlsh-advsimd-elt) (want "sqrdmlsh h0, h1, v15.h[5]" (v 0) #x7FFF)
(want "  fpsr" (fpsr) #x08000000)
;; sizes 00 and 11 are undefined
(setf (a64-exc *cpu*) 0)
(a64-execute *cpu* (isa-encode 'a64 'sqrdmlah-advsimd-vec-accum-simd :q 1 :size 0 :rm 2 :rn 1 :rd 0))
(want "sqrdmlah v0.16b: undefined" (a64-exc *cpu*) +exc-illegal+)
(setf (a64-exc *cpu*) 0)
(a64-execute *cpu* (isa-encode 'a64 'sqrdmlsh-advsimd-elt :size 3 :rn 1 :rd 0))
(want "sqrdmlsh d0 (by element): undefined" (a64-exc *cpu*) +exc-illegal+)
;; sdot, udot: four byte products added to each word, modulo 2^32; lane 0
;; #x7FFFFFFF + 4 x 128 x 128 = #x8000FFFF signed (-128 squared) and unsigned
(defconstant +b1+ #xFFFFFFFF04030201007F01FF80808080)
(defconstant +b2+ #xFFFFFFFF08070605057FFFFF80808080)
(defconstant +d+ #x00000000FFFFFFFF000000107FFFFFFF)
(setv 0 +d+) (setv 1 +b1+) (setv 2 +b2+)
(run-word #x4E829420 'sdot-advsimd-vec) (want "sdot v0.4s, v1.16b, v2.16b" (v 0) #x000000040000004500003F118000FFFF)
(setv 0 +d+)
(run-word #x2E829420 'udot-advsimd-vec) (want "udot v0.2s, v1.8b, v2.8b" (v 0) #x000000000000000000013E118000FFFF)
(setv 0 +d+)
(run-word #x4FB2E820 'sdot-advsimd-elt) (want "sdot v0.4s, v1.16b, v18.4b[3]" (v 0) #xFFFFFF84000001F5FFFFFF917FFFC1FF)
(setv 0 +d+)
(run-word #x6F82E020 'udot-advsimd-elt) (want "udot v0.4s, v1.16b, v2.4b[0]" (v 0) #x0001FE00000004FF0000BF908000FFFF)
(want "  fpsr" (fpsr) 0)
;; a size other than 10 is undefined
(setf (a64-exc *cpu*) 0)
(a64-execute *cpu* (isa-encode 'a64 'sdot-advsimd-vec :q 1 :size 1 :rm 2 :rn 1 :rd 0))
(want "sdot with size 01: undefined" (a64-exc *cpu*) +exc-illegal+)
(setf (a64-exc *cpu*) 0)
(a64-execute *cpu* (isa-encode 'a64 'udot-advsimd-elt :q 1 :size 3 :rn 1 :rd 0))
(want "udot (by element) with size 11: undefined" (a64-exc *cpu*) +exc-illegal+)

(format t "~:[FAIL (~D)~;PASS~]~%" (= *fails* 0) *fails*)
