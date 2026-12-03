;;;; rsp.lisp - the N64 RSP's scalar unit: its own instructions, DMEM and IMEM, COP0, BREAK and the step.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translated from [AETHER64] src/rsp/rsp_core.c (EXECUTE, STEP, LOAD,
;;;; STORE, BRANCH, DO-BREAK, RSP-COP0-READ, SU-COP0-WRITE) and
;;;; include/aether64/rsp.h, with [N64BREW] "Reality Signal Processor/CPU
;;;; Core". The model is model/rsp.lisp, its encodings rspenc.lisp. The
;;;; instructions that mips1.lisp's bodies describe exactly (the ALU,
;;;; shifts, slt, lui, the branches without a link, J, JR, BREAK) are
;;;; those; this file has the RSP's own:
;;;;
;;;;  - ADD, ADDI and SUB never trap: they are ADDU, ADDIU and SUBU
;;;;    ("ADD(U)", "ADDI(U)", "SUB(U)").
;;;;  - The pc is 12 bits, a byte offset in IMEM: "branch and jump targets
;;;;    wrap". mips-pc, mips-npc and mips-nnpc hold it (0 .. FFCh): the
;;;;    step cuts every target to "target & 0xFFC" (RSP-STEP-POST), and a
;;;;    link is "(pc + 8) & 0xFFC" (JAL, JALR, BLTZAL, BGEZAL here).
;;;;  - The fetch reads IMEM, which is guest memory at 0400_1000h + (pc &
;;;;    FFCh) (src/sys/n64/README.md "Memory"), big-endian (RSP-FETCH).
;;;;  - Loads and stores reach DMEM, guest memory at 0400_0000h + (address &
;;;;    FFFh), directly (not through a machine's bus, bus.lisp): "DMEM
;;;;    accesses may be unaligned and wrap at 4 KiB". Each is made of byte
;;;;    accesses, big-endian, each byte's address wrapped (RSP-DMEM-READ).
;;;;    LWU is LW.
;;;;  - COP0 is the SP's registers (0-7) and the DP's command registers
;;;;    (8-15), "rd &= 15": MFC0 and MTC0 call RSP-COP0-READ and
;;;;    RSP-COP0-WRITE, which the machine defines again (src/sys/n64). The
;;;;    definitions here are a store of 16 registers, for the ISA's tests.
;;;;  - A word that no instruction encodes does nothing (RSP-RESERVED).
;;;;  - No exceptions. mips-exc is a request to stop, never an exception:
;;;;    BREAK leaves +exc-break+ ("BREAK halts the RSP, sets
;;;;    SP_STATUS.BROKE and, if enabled, raises the SP interrupt", the
;;;;    machine's part), and a machine that halts the RSP from an MTC0 to
;;;;    SP_STATUS leaves +rsp-halt+. Either way the instruction completes:
;;;;    the pc moves past it, as [AETHER64]'s STEP advances the pc before
;;;;    the instruction runs (SP_PC then reads the next instruction), and
;;;;    RSP-RUN returns. The machine clears mips-exc before it runs the RSP
;;;;    again.
;;;;
;;;; The run: (rsp-step cpu) and (rsp-run cpu stop max) from exec.lisp's
;;;; DEFINE-MIPS-CPU, with this file's hooks RSP-FETCH, RSP-RESERVED and
;;;; RSP-STEP-POST; (rsp-set-pc cpu pc) starts the RSP at PC (SP_PC). STOP
;;;; is a pc (12 bits; #xFFFFFFFF never stops).
;;;;
;;;; Not described: the timing. [AETHER64] counts one RCP cycle per
;;;; instruction plus a stall cycle for a taken branch and for an
;;;; instruction that reads the register a load, MFC0, MFC2 or CFC2 wrote
;;;; just before it (rsp_internal.h RSP-LOADS, RSP-READS, "The pipeline");
;;;; the machine's budget of cycles is its own.
;;;;
;;;; LLE only: nothing. Commercial microcode runs on the RSP in both modes
;;;; (src/sys/n64/README.md "HLE and LLE"), and the scalar unit has no
;;;; behaviour that only test programs use.

(in-package :isa.mips)

(defconstant +rsp-dmem+ #x04000000)
(defconstant +rsp-imem+ #x04001000)
(defconstant +rsp-halt+ 255)           ; mips-exc: the machine halted the RSP (header)

;;; ---- DMEM and IMEM -------------------------------------------------------------------

;; the byte at DMEM offset A, A wrapped to 12 bits ("dmem_r8": "rsp->dmem[addr & 0xFFF]")
(defmacro dmem8 (a) `(mem-read 8 (+ +rsp-dmem+ (wrap 12 ,a))))
(defmacro set-dmem8 (a v) `(mem-write 8 (+ +rsp-dmem+ (wrap 12 ,a)) (wrap 8 ,v)))

;; the N-bit big-endian value at DMEM offset A, each byte's address wrapped
;; at 4 KiB ("for (n = 0; n < size; n++) v = (v << 8) | dmem_r8(rsp, addr + n)")
(defmacro rsp-dmem-read (n a)
  (let ((g (gensym "A")) (bytes (floor n 8)))
    `(let ((,g ,a))
       (logior ,@(loop for i below bytes
                       collect `(ash (dmem8 (+ ,g ,i)) ,(* 8 (- bytes 1 i))))))))

;; write the low N bits of V big-endian at DMEM offset A, wrapping
(defmacro rsp-dmem-write (n a v)
  (let ((ga (gensym "A")) (gv (gensym "V")) (bytes (floor n 8)))
    `(let ((,ga ,a) (,gv ,v))
       ,@(loop for i below bytes
               collect `(set-dmem8 (+ ,ga ,i) (ash ,gv ,(- (* 8 (- bytes 1 i))))))
       nil)))

;; a load's or store's DMEM offset: "a + f_simm(i)", cut to 12 bits
(defmacro rsp-addr (base imm) `(wrap 12 (+ (reg gpr ,base) (sext 16 ,imm))))

;; an address as the 12-bit pc holds it: "target & 0xFFC"
(defmacro rsp-pc (a) `(logand ,a #xFFC))

;;; ---- the step's hooks (exec.lisp) ----------------------------------------------------

;; the instruction word at pc, from IMEM: "be32_load(&rsp->imem[pc & 0xFFC])"
(defmacro rsp-fetch () `(mem-read 32 (+ +rsp-imem+ (rsp-pc (mips-pc cpu)))))

;; a word no instruction encodes: nothing ("default: break")
(defmacro rsp-reserved () nil)

;; after the instruction: the targets it set cut to the 12-bit pc; a stop
;; request (BREAK, a halt) completes the instruction, so that the pc is past
;; it (header)
(defmacro rsp-step-post ()
  '(progn
     (setf (mips-npc cpu) (rsp-pc (mips-npc cpu))
           (mips-nnpc cpu) (rsp-pc (mips-nnpc cpu)))
     (unless (= (mips-exc cpu) 0)
       (step-end)
       (setf (mips-bd cpu) (mips-jmp cpu)))))

;;; ---- COP0: the SP's and DP's registers ----------------------------------------------
;;; 0 SP_MEM_ADDR, 1 SP_DRAM_ADDR, 2 SP_RD_LEN, 3 SP_WR_LEN, 4 SP_STATUS,
;;; 5 SP_DMA_FULL, 6 SP_DMA_BUSY, 7 SP_SEMAPHORE, 8 DPC_START, 9 DPC_END,
;;; 10 DPC_CURRENT, 11 DPC_STATUS, 12 DPC_CLOCK, 13 DPC_BUFBUSY,
;;; 14 DPC_PIPEBUSY, 15 DPC_TMEM (rsp_core.c RSP-DISASM). The machine
;;; defines RSP-COP0-READ and RSP-COP0-WRITE again with the registers'
;;; effects (DMA, the semaphore, the RDP).

(declaim (type (simple-array (unsigned-byte 32) (16)) *rsp-cop0*))
(defvar *rsp-cop0* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
  "the default COP0 registers: a plain store, for the ISA's tests")

(declaim (notinline rsp-cop0-read rsp-cop0-write))

(defun rsp-cop0-read (n)
  "MFC0: the value of COP0 register N (0-15)"
  (declare (type (unsigned-byte 4) n))
  (aref *rsp-cop0* n))

(defun rsp-cop0-write (n v)
  "MTC0: write V to COP0 register N (0-15)"
  (declare (type (unsigned-byte 4) n) (type (unsigned-byte 32) v))
  (setf (aref *rsp-cop0* n) v)
  nil)

;; MFC0: "r[rt] = rsp_cop0_read(sys, rd)", rd & 15
(defmips mfc0 (:only :rsp) (:asm "mfc0" rt rd) (:doc "Move From COP0 (an SP or DP register)")
  (set-reg gpr rt (rsp-cop0-read (wrap 4 rd))))

;; MTC0: "su_cop0_write(sys, rd, b)"
(defmips mtc0 (:only :rsp) (:asm "mtc0" rt rd) (:doc "Move To COP0 (an SP or DP register)")
  (rsp-cop0-write (wrap 4 rd) (wrap 32 (reg gpr rt))))

;;; ---- arithmetic that never traps ----------------------------------------------------

;; "case 0x20: case 0x21: r[rd] = a + b" (ADD(U))
(defmips add (:only :rsp) (:asm "add" rd rs rt) (:doc "Add Word (no overflow trap on the RSP)")
  (set-gpr32 rd (+ (reg gpr rs) (reg gpr rt))))

;; "case 0x08: case 0x09: r[rt] = a + f_simm(i)" (ADDI(U))
(defmips addi (:only :rsp) (:asm "addi" rt rs (simm imm)) (:doc "Add Immediate Word (no overflow trap on the RSP)")
  (set-gpr32 rt (+ (reg gpr rs) (sext 16 imm))))

;; "case 0x22: case 0x23: r[rd] = a - b" (SUB(U))
(defmips sub (:only :rsp) (:asm "sub" rd rs rt) (:doc "Subtract Word (no overflow trap on the RSP)")
  (set-gpr32 rd (- (reg gpr rs) (reg gpr rt))))

;;; ---- jumps and branches that link: a 12-bit link -----------------------------------

;; JAL: "r[31] = (pc + 8) & 0xFFC; branch(rsp, true, (i & 0x3FF'FFFF) << 2)"
(defmips jal (:only :rsp) (:asm "jal" (j-abs target)) (:doc "Jump and Link (12-bit pc)")
  (set-reg gpr 31 (rsp-pc (link-address)))
  (branch-to (rsp-pc (ash target 2))))

;; JALR: "r[rd] = (pc + 8) & 0xFFC; branch(rsp, true, a)", a read first
(defmips jalr (:only :rsp) (:asm "jalr" rd rs) (:doc "Jump and Link Register (12-bit pc)")
  (let ((target (reg gpr rs)))
    (set-reg gpr rd (rsp-pc (link-address)))
    (branch-to (rsp-pc target))))

;; BLTZAL, BGEZAL: "r[31] = (pc + 8) & 0xFFC; branch(rsp, (i32)a < 0, btarget)",
;; the condition read before the link
(defmips bltzal (:only :rsp) (:asm "bltzal" rs (b-rel offset)) (:doc "Branch on Less Than Zero and Link (12-bit pc)")
  (let ((c (< (sgpr rs) 0)))
    (set-reg gpr 31 (rsp-pc (link-address)))
    (when c (branch-to (rsp-pc (branch-target offset))))))

(defmips bgezal (:only :rsp) (:asm "bgezal" rs (b-rel offset)) (:doc "Branch on Greater Than or Equal to Zero and Link (12-bit pc)")
  (let ((c (>= (sgpr rs) 0)))
    (set-reg gpr 31 (rsp-pc (link-address)))
    (when c (branch-to (rsp-pc (branch-target offset))))))

;;; ---- loads and stores: DMEM, misaligned, wrapping ----------------------------------

;; "r[rt] = (u32)(i32)(i8)load(rsp, a + f_simm(i), 1)" ...
(defmips lb (:only :rsp) (:asm "lb" rt (simm imm) rs) (:doc "Load Byte (DMEM)")
  (set-gpr32 rt (sext 8 (rsp-dmem-read 8 (rsp-addr rs imm)))))

(defmips lbu (:only :rsp) (:asm "lbu" rt (simm imm) rs) (:doc "Load Byte Unsigned (DMEM)")
  (set-reg gpr rt (rsp-dmem-read 8 (rsp-addr rs imm))))

(defmips lh (:only :rsp) (:asm "lh" rt (simm imm) rs) (:doc "Load Halfword (DMEM, any alignment)")
  (set-gpr32 rt (sext 16 (rsp-dmem-read 16 (rsp-addr rs imm)))))

(defmips lhu (:only :rsp) (:asm "lhu" rt (simm imm) rs) (:doc "Load Halfword Unsigned (DMEM, any alignment)")
  (set-reg gpr rt (rsp-dmem-read 16 (rsp-addr rs imm))))

(defmips lw (:only :rsp) (:asm "lw" rt (simm imm) rs) (:doc "Load Word (DMEM, any alignment)")
  (set-reg gpr rt (rsp-dmem-read 32 (rsp-addr rs imm))))

;; "case 0x23: case 0x27: ... load(rsp, a + f_simm(i), 4)" (LW, LWU)
(defmips lwu (:only :rsp) (:asm "lwu" rt (simm imm) rs) (:doc "Load Word Unsigned (DMEM; LW on the RSP)")
  (set-reg gpr rt (rsp-dmem-read 32 (rsp-addr rs imm))))

(defmips sb (:only :rsp) (:asm "sb" rt (simm imm) rs) (:doc "Store Byte (DMEM)")
  (rsp-dmem-write 8 (rsp-addr rs imm) (reg gpr rt)))

(defmips sh (:only :rsp) (:asm "sh" rt (simm imm) rs) (:doc "Store Halfword (DMEM, any alignment)")
  (rsp-dmem-write 16 (rsp-addr rs imm) (reg gpr rt)))

(defmips sw (:only :rsp) (:asm "sw" rt (simm imm) rs) (:doc "Store Word (DMEM, any alignment)")
  (rsp-dmem-write 32 (rsp-addr rs imm) (reg gpr rt)))

;;; ---- starting it ----------------------------------------------------------------

(defun rsp-set-pc (cpu pc)
  "start CPU (the RSP) at PC, as a write of SP_PC does: \"rsp->pc = value &
   0xFFC; rsp->next_pc = (rsp->pc + 4) & 0xFFC\", nothing pending"
  (declare (type mips cpu) (type (unsigned-byte 32) pc))
  (mips-reset cpu (rsp-pc pc))
  (setf (mips-npc cpu) (rsp-pc (mips-npc cpu))
        (mips-nnpc cpu) (rsp-pc (mips-nnpc cpu))))

;; an assembled program into IMEM at byte offset ORIGIN (big-endian words)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rsp-load-program (program origin)
    "assemble PROGRAM for the RSP at ORIGIN (an IMEM offset) into IMEM; ->
     the offset after it"
    (let ((at origin))
      (dolist (w (mips-assemble :rsp program origin) at)
        (mem-write 32 (+ +rsp-imem+ (logand at #xFFC)) w)
        (setq at (+ at 4))))))
