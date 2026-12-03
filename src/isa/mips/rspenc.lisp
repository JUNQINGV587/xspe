;;;; rspenc.lisp - the encodings of the N64's RSP (model rsp): its scalar subset of MIPS, COP0, COP2 and the vector loads and stores.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; binutils has no RSP, so its encodings are written here by hand, from
;;;; [AETHER64]'s decoder (src/rsp/rsp_core.c EXECUTE, src/rsp/rsp_vu.c
;;;; RSP-VU-EXECUTE, MOVES, RSP-VU-LOAD, RSP-VU-STORE; include/aether64/
;;;; rsp.h) and checked against [N64BREW] "Reality Signal Processor/CPU
;;;; Core" and "Reality Signal Processor/CPU Core/Vector Unit". Loaded after
;;;; gen/opcodes.lisp and before mips1.lisp, so that mips1.lisp's shared
;;;; bodies see the RSP's encodings.
;;;;
;;;; The RSP decodes less than binutils' MIPS: SPECIAL by its function
;;;; field only, REGIMM by rt, BLEZ/BGTZ and LUI without the unused register
;;;; field, COP0 and the COP2 moves by rs only. The bits it does not decode
;;;; are "." here (the assembler leaves them 0), so a word with them set
;;;; runs as the hardware runs it. A word that no instruction below encodes
;;;; does nothing (rsp.lisp RSP-RESERVED): the RSP has no reserved
;;;; instruction exception ("their encodings execute as no-ops",
;;;; rsp_core.c), and no multiply, divide, 64-bit, branch-likely, LL/SC,
;;;; trap, LWL/LWR/SWL/SWR or COP1 instruction.
;;;;
;;;; :own t marks an encoding whose instruction the RSP describes itself
;;;; (defmips.lisp): ADD, ADDI and SUB (no overflow trap), JAL, JALR,
;;;; BLTZAL and BGEZAL (a 12-bit link), the loads and stores (DMEM), COP0,
;;;; and all of COP2. The others run mips1.lisp's bodies, which are the
;;;; RSP's behaviour on 32-bit registers; their branch and jump targets are
;;;; cut to the 12-bit pc by the step (rsp.lisp RSP-STEP-POST).
;;;;
;;;; COP2 ([AETHER64] rsp_vu.c, its header):
;;;;   computational  010010 1 e:4 vt:5 vs:5 vd:5 function
;;;;   moves          010010 rs:5 rt:5 vs:5 e:4 ....... (rs 0 MFC2, 2 CFC2,
;;;;                  4 MTC2, 6 CTC2)
;;;;   LWC2, SWC2     110010/111010 base:5 vt:5 op:5 e:4 offset:7, the
;;;;                  offset signed and scaled by the access's size
;;;; The field names: vt vs vd the vector registers, e the element (a
;;;; selector of vt's lanes in a computation, a byte of the register in a
;;;; move, load or store), offset the 7-bit offset as the word holds it
;;;; (the assembler takes it unscaled).

(in-package :isa.mips)

;;; ---- the scalar unit (rsp_core.c EXECUTE) ---------------------------------------------

;; SPECIAL, by its function field
(defmipsenc sll   "000000 ..... rt:5 rd:5 sa:5 000000" :in (:rsp) :args "d,w,<")
(defmipsenc srl   "000000 ..... rt:5 rd:5 sa:5 000010" :in (:rsp) :args "d,w,<")
(defmipsenc sra   "000000 ..... rt:5 rd:5 sa:5 000011" :in (:rsp) :args "d,w,<")
(defmipsenc sllv  "000000 rs:5 rt:5 rd:5 ..... 000100" :in (:rsp) :args "d,t,s")
(defmipsenc srlv  "000000 rs:5 rt:5 rd:5 ..... 000110" :in (:rsp) :args "d,t,s")
(defmipsenc srav  "000000 rs:5 rt:5 rd:5 ..... 000111" :in (:rsp) :args "d,t,s")
(defmipsenc jr    "000000 rs:5 ............... 001000" :in (:rsp) :args "s" :pinfo (:ubd))
(defmipsenc jalr  "000000 rs:5 ..... rd:5 ..... 001001" :in (:rsp) :args "d,s" :pinfo (:ubd) :own t)
(defmipsenc break "000000 code:10 code2:10 001101" :in (:rsp) :args "c,q" :pinfo (:trap))
(defmipsenc add   "000000 rs:5 rt:5 rd:5 ..... 100000" :in (:rsp) :args "d,v,t" :own t)
(defmipsenc addu  "000000 rs:5 rt:5 rd:5 ..... 100001" :in (:rsp) :args "d,v,t")
(defmipsenc sub   "000000 rs:5 rt:5 rd:5 ..... 100010" :in (:rsp) :args "d,v,t" :own t)
(defmipsenc subu  "000000 rs:5 rt:5 rd:5 ..... 100011" :in (:rsp) :args "d,v,t")
(defmipsenc and   "000000 rs:5 rt:5 rd:5 ..... 100100" :in (:rsp) :args "d,v,t")
(defmipsenc or    "000000 rs:5 rt:5 rd:5 ..... 100101" :in (:rsp) :args "d,v,t")
(defmipsenc xor   "000000 rs:5 rt:5 rd:5 ..... 100110" :in (:rsp) :args "d,v,t")
(defmipsenc nor   "000000 rs:5 rt:5 rd:5 ..... 100111" :in (:rsp) :args "d,v,t")
(defmipsenc slt   "000000 rs:5 rt:5 rd:5 ..... 101010" :in (:rsp) :args "d,v,t")
(defmipsenc sltu  "000000 rs:5 rt:5 rd:5 ..... 101011" :in (:rsp) :args "d,v,t")

;; REGIMM, by rt
(defmipsenc bltz   "000001 rs:5 00000 offset:16" :in (:rsp) :args "s,p" :pinfo (:cbd))
(defmipsenc bgez   "000001 rs:5 00001 offset:16" :in (:rsp) :args "s,p" :pinfo (:cbd))
(defmipsenc bltzal "000001 rs:5 10000 offset:16" :in (:rsp) :args "s,p" :pinfo (:cbd) :own t)
(defmipsenc bgezal "000001 rs:5 10001 offset:16" :in (:rsp) :args "s,p" :pinfo (:cbd) :own t)

(defmipsenc j     "000010 target:26" :in (:rsp) :args "a" :pinfo (:ubd))
(defmipsenc jal   "000011 target:26" :in (:rsp) :args "a" :pinfo (:ubd) :own t)
(defmipsenc beq   "000100 rs:5 rt:5 offset:16" :in (:rsp) :args "s,t,p" :pinfo (:cbd))
(defmipsenc bne   "000101 rs:5 rt:5 offset:16" :in (:rsp) :args "s,t,p" :pinfo (:cbd))
(defmipsenc blez  "000110 rs:5 ..... offset:16" :in (:rsp) :args "s,p" :pinfo (:cbd))
(defmipsenc bgtz  "000111 rs:5 ..... offset:16" :in (:rsp) :args "s,p" :pinfo (:cbd))
(defmipsenc addi  "001000 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,j" :own t)
(defmipsenc addiu "001001 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,j")
(defmipsenc slti  "001010 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,j")
(defmipsenc sltiu "001011 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,j")
(defmipsenc andi  "001100 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,i")
(defmipsenc ori   "001101 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,i")
(defmipsenc xori  "001110 rs:5 rt:5 imm:16" :in (:rsp) :args "t,r,i")
(defmipsenc lui   "001111 ..... rt:5 imm:16" :in (:rsp) :args "t,u")

;; COP0, by rs: the SP's and DP's registers (rsp.lisp)
(defmipsenc mfc0 "010000 00000 rt:5 rd:5 ..........." :in (:rsp) :args "t,G" :own t)
(defmipsenc mtc0 "010000 00100 rt:5 rd:5 ..........." :in (:rsp) :args "t,G" :own t)

;; the loads and stores, into DMEM (LWU is LW: "LW, LWU")
(defmipsenc lb  "100000 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:lm) :own t)
(defmipsenc lh  "100001 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:lm) :own t)
(defmipsenc lw  "100011 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:lm) :own t)
(defmipsenc lbu "100100 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:lm) :own t)
(defmipsenc lhu "100101 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:lm) :own t)
(defmipsenc lwu "100111 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:lm) :own t)
(defmipsenc sb  "101000 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:sm) :own t)
(defmipsenc sh  "101001 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:sm) :own t)
(defmipsenc sw  "101011 rs:5 rt:5 imm:16" :in (:rsp) :args "t,o(b)" :pinfo (:sm) :own t)

;;; ---- COP2, the vector unit (rsp_vu.c) ------------------------------------------------

;; the moves (MOVES), by rs; e is the byte of vs (MFC2, MTC2), unused in CFC2 and CTC2
(defmipsenc mfc2 "010010 00000 rt:5 vs:5 e:4 ......." :in (:rsp) :args "" :own t)
(defmipsenc cfc2 "010010 00010 rt:5 vs:5 ..........." :in (:rsp) :args "" :own t)
(defmipsenc mtc2 "010010 00100 rt:5 vs:5 e:4 ......." :in (:rsp) :args "" :own t)
(defmipsenc ctc2 "010010 00110 rt:5 vs:5 ..........." :in (:rsp) :args "" :own t)

(defmacro defrspenc-table (form prefix &rest entries)
  "one DEFMIPSENC of the RSP per (name number): PREFIX, then NUMBER in the
   bits FORM names (:function the low 6, :op bits 15..11 of a vector load
   or store, with its fields around it)"
  `(progn
     ,@(loop for (name n) in entries
             collect `(defmipsenc ,name
                        ,(ecase form
                           (:function (format nil "~A e:4 vt:5 vs:5 vd:5 ~6,'0B" prefix n))
                           (:op (format nil "~A rs:5 vt:5 ~5,'0B e:4 offset:7" prefix n)))
                        :in (:rsp) :args "" :own t))))

;; the computational instructions (RSP-VU-EXECUTE), by function; the names
;; in brackets are [AETHER64]'s for functions the RSP does not have
;; (rsp_core.c VU-OPS), which still run: rspvu.lisp
(defrspenc-table :function "0100101"
  (vmulf #x00) (vmulu #x01) (vrndp #x02) (vmulq #x03)
  (vmudl #x04) (vmudm #x05) (vmudn #x06) (vmudh #x07)
  (vmacf #x08) (vmacu #x09) (vrndn #x0A) (vmacq #x0B)
  (vmadl #x0C) (vmadm #x0D) (vmadn #x0E) (vmadh #x0F)
  (vadd #x10) (vsub #x11) (vsut #x12) (vabs #x13)
  (vaddc #x14) (vsubc #x15) (vaddb #x16) (vsubb #x17)
  (vaccb #x18) (vsucb #x19) (vsad #x1A) (vsac #x1B)
  (vsum #x1C) (vsar #x1D) (v30 #x1E) (v31 #x1F)
  (vlt #x20) (veq #x21) (vne #x22) (vge #x23)
  (vcl #x24) (vch #x25) (vcr #x26) (vmrg #x27)
  (vand #x28) (vnand #x29) (vor #x2A) (vnor #x2B)
  (vxor #x2C) (vnxor #x2D) (v46 #x2E) (v47 #x2F)
  (vrcp #x30) (vrcpl #x31) (vrcph #x32) (vmov #x33)
  (vrsq #x34) (vrsql #x35) (vrsqh #x36) (vnop #x37)
  (v70 #x38) (v71 #x39) (v72 #x3A) (v73 #x3B)
  (v74 #x3C) (v75 #x3D) (v76 #x3E) (vnull #x3F))

;; LWC2 (RSP-VU-LOAD), by op; LWV (#x0A) and ops 12-31 do nothing (no encoding)
(defrspenc-table :op "110010"
  (lbv #x00) (lsv #x01) (llv #x02) (ldv #x03) (lqv #x04) (lrv #x05)
  (lpv #x06) (luv #x07) (lhv #x08) (lfv #x09) (ltv #x0B))

;; SWC2 (RSP-VU-STORE), by op; ops 12-31 do nothing
(defrspenc-table :op "111010"
  (sbv #x00) (ssv #x01) (slv #x02) (sdv #x03) (sqv #x04) (srv #x05)
  (spv #x06) (suv #x07) (shv #x08) (sfv #x09) (swv #x0A) (stv #x0B))
