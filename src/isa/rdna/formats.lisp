;;;; formats.lisp - RDNA 2's encoding families (microcode formats), from the guide's chapter 13.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [RDNA2ISA] chapter 13, "Microcode Formats" (Table 62 lists them), one
;;;; DEFRDNAFMT per family with the field table of its section: bits the
;;;; tables leave out are reserved and not decoded (.). Fields are the
;;;; guide's names in lower case, - for _. Where the guide splits the
;;;; opcode, OP is its low bits and OP-HI its high bits: MTBUF's opcode is
;;;; bit 53 above bits 18-16 (13.6.1), MIMG's bit 0 above bits 24-18
;;;; (13.7.1). FLAT, GLOBAL and SCRATCH share one encoding told apart by SEG
;;;; (13.8: 0 flat, 1 scratch, 2 global), written here as fixed bits. VOP3A
;;;; and VOP3B share an encoding too; the opcode chooses the layout (13.3.5:
;;;; VOP3B is that of the instructions writing an SGPR as well, such as
;;;; V_ADD_CO_U32, V_DIV_SCALE). DPP16, DPP8, SDWA and SDWAB (13.3.7-13.3.10)
;;;; are the second dword of a VOP1, VOP2 or VOPC whose SRC0 is 250, 233 or
;;;; 234, 249 (state.lisp's +src-...+): :ext, numbered over that dword.
;;;; VOPD is RDNA 3's (gfx11) and is not here.
;;;;
;;;; RDNA 1 (gfx10.1, which AnyPS5 [ANYPS5] takes the PS5's gfx1013 to be)
;;;; has the same families and layouts; the two differ in opcodes, which is
;;;; the opcode table's business (defrdna.lisp).

(in-package :isa.rdna)

;;; ---- 13.1 Scalar ALU and control -------------------------------------------------------------

(defrdnafmt sop2 32 "10 op:7 sdst:7 ssrc1:8 ssrc0:8" :section "13.1.1")
(defrdnafmt sopk 32 "1011 op:5 sdst:7 simm16:16" :section "13.1.2")
(defrdnafmt sop1 32 "101111101 sdst:7 op:8 ssrc0:8" :section "13.1.3")
(defrdnafmt sopc 32 "101111110 op:7 ssrc1:8 ssrc0:8" :section "13.1.4")
(defrdnafmt sopp 32 "101111111 op:7 simm16:16" :section "13.1.5")

;;; ---- 13.2 Scalar memory -----------------------------------------------------------------------

(defrdnafmt smem 64
  "soffset:7 .... offset:21 | 111101 op:8 . glc:1 . dlc:1 . sdata:7 sbase:6" :section "13.2.1")

;;; ---- 13.3 Vector ALU ----------------------------------------------------------------------------

(defrdnafmt vop2 32 "0 op:6 vdst:8 vsrc1:8 src0:9" :section "13.3.1")
(defrdnafmt vop1 32 "0111111 vdst:8 op:8 src0:9" :section "13.3.2")
(defrdnafmt vopc 32 "0111110 op:8 vsrc1:8 src0:9" :section "13.3.3")
(defrdnafmt vop3a 64
  "neg:3 omod:2 src2:9 src1:9 src0:9 | 110101 op:10 clmp:1 opsel:4 abs:3 vdst:8" :section "13.3.4")
(defrdnafmt vop3b 64
  "neg:3 omod:2 src2:9 src1:9 src0:9 | 110101 op:10 clmp:1 sdst:7 vdst:8" :section "13.3.5")
;; OPSEL-HI's bits for sources 0 and 1 are 59-60, for source 2 bit 14 (OPSEL-HI2)
(defrdnafmt vop3p 64
  "neg:3 opsel-hi:2 src2:9 src1:9 src0:9 | 110011 ... op:7 clmp:1 opsel-hi2:1 opsel:3 neg-hi:3 vdst:8"
  :section "13.3.6")
;; the second dword after a VOP1/VOP2/VOPC with SRC0 = 249 (VOPC: SDWAB)
(defrdnafmt sdwa 32
  "s1:1 . src1-abs:1 src1-neg:1 src1-sext:1 src1-sel:3 s0:1 . src0-abs:1 src0-neg:1 src0-sext:1 src0-sel:3 omod:2 clmp:1 dst-u:2 dst-sel:3 src0:8"
  :ext t :section "13.3.7")
(defrdnafmt sdwab 32
  "s1:1 . src1-abs:1 src1-neg:1 src1-sext:1 src1-sel:3 s0:1 . src0-abs:1 src0-neg:1 src0-sext:1 src0-sel:3 sd:1 sdst:7 src0:8"
  :ext t :section "13.3.8")
;; SRC0 = 250
(defrdnafmt dpp16 32
  "row-mask:4 bank-mask:4 src1-abs:1 src1-neg:1 src0-abs:1 src0-neg:1 bc:1 fi:1 . dpp-ctrl:9 src0:8"
  :ext t :section "13.3.9")
;; SRC0 = 233 or 234
(defrdnafmt dpp8 32
  "lane-sel7:3 lane-sel6:3 lane-sel5:3 lane-sel4:3 lane-sel3:3 lane-sel2:3 lane-sel1:3 lane-sel0:3 src0:8"
  :ext t :section "13.3.10")

;;; ---- 13.4 Parameter interpolation -------------------------------------------------------

(defrdnafmt vintrp 32 "110010 vdst:8 op:2 attr:6 attr-chan:2 vsrc:8" :section "13.4.1")

;;; ---- 13.5 LDS and GDS ----------------------------------------------------------------------

(defrdnafmt ds 64
  "vdst:8 data1:8 data0:8 addr:8 | 110110 . op:8 gds:1 offset1:8 offset0:8" :section "13.5.1")

;;; ---- 13.6 Vector memory buffer -----------------------------------------------------------

(defrdnafmt mtbuf 64
  "soffset:8 tfe:1 slc:1 op-hi:1 srsrc:5 vdata:8 vaddr:8 | 111010 format:7 op:3 dlc:1 glc:1 idxen:1 offen:1 offset:12"
  :section "13.6.1")
(defrdnafmt mubuf 64
  "soffset:8 tfe:1 slc:1 . srsrc:5 vdata:8 vaddr:8 | 111000 op:8 . lds:1 dlc:1 glc:1 idxen:1 offen:1 offset:12"
  :section "13.6.2")

;;; ---- 13.7 Vector memory image -------------------------------------------------------------

;; NSA (non-sequential addresses): 1-3 more dwords of VGPR numbers follow
(defrdnafmt mimg 64
  "d16:1 a16:1 .... ssamp:5 srsrc:5 vdata:8 vaddr:8 | 111100 slc:1 op:7 lwe:1 tfe:1 r128:1 . glc:1 unrm:1 dmask:4 dlc:1 . dim:3 nsa:2 op-hi:1"
  :section "13.7.1")

;;; ---- 13.8 Flat, global, scratch ----------------------------------------------------------

(defrdnafmt flat 64
  "vdst:8 . saddr:7 data:8 addr:8 | 110111 . op:7 slc:1 glc:1 00 lds:1 dlc:1 offset:12" :section "13.8.1")
(defrdnafmt scratch 64
  "vdst:8 . saddr:7 data:8 addr:8 | 110111 . op:7 slc:1 glc:1 01 lds:1 dlc:1 offset:12" :section "13.8.3")
(defrdnafmt global 64
  "vdst:8 . saddr:7 data:8 addr:8 | 110111 . op:7 slc:1 glc:1 10 lds:1 dlc:1 offset:12" :section "13.8.2")

;;; ---- 13.9 Export ------------------------------------------------------------------------------

(defrdnafmt exp 64
  "vsrc3:8 vsrc2:8 vsrc1:8 vsrc0:8 | 111110 ............. vm:1 done:1 compr:1 target:6 en:4" :section "13.9.1")

;;; ---- the classifier ----------------------------------------------------------------------------

;; (rdna-format-of dword) -> the family of a first dword, or -1;
;; (rdna-format-dwords index) -> its dwords before any literal, DPP/SDWA or
;; NSA dword (1 or 2), 0 for -1
(define-rdna-classifier rdna-format-of rdna-format-dwords)
