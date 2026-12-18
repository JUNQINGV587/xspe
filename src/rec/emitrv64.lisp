;;;; emitrv64.lisp - writing a block's RV64 code: the host layer of the recompiler on RISC-V 64 (RV64G / LP64D).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The RV64 host supplies the forms for the scalar protocol in emit.lisp and
;;;; the thin instruction hooks for host-neutral aot.lisp. Every word is an
;;;; encoding of src/isa/rv64 (gen/opcodes.lisp) with its fields filled via
;;;; RV64W, so no opcode bit pattern is duplicated by hand.
;;;;
;;;; A block is a function uint32_t block(state *cpu, uint8_t *mem), LP64D:
;;;;
;;;;   exit:   ld ra, 0(sp); ld s0..s11, 8..96(sp); addi sp, sp, 112; jalr x0, ra, 0
;;;;   entry:  addi sp, sp, -112; sd ra, 0(sp); sd s0..s11, 8..96(sp)
;;;;           addi context, a0, 0; addi membase, a1, 0
;;;;           ld alias, off(context)     (each hot guest GPR)
;;;;           ... one guest instruction after the other ...
;;;;           sd alias, off(context)     (each one written)
;;;;           pc = npc = the next guest address; a0 = instructions run; jal x0, exit
;;;;
;;;; Context and membase live in callee-saved registers (s6/s7 by regmap-derive),
;;;; so calls into the interpreter or host functions preserve them without save/restore.
;;;; X5 (t0 = +rv64-ip0+) and X6 (t1 = +rv64-ip1+) are the emitter's own scratch
;;;; registers (reserved via :own in regmap.lisp), never allocated as temps or aliases.

(in-package :rec)

;;; ---- the encoder ------------------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun rv64-enc-insn (name)
    (find-insn 'isa.rv64::rv64 (intern (symbol-name name) :isa.rv64))))

(defmacro rv64w (name &rest fields)
  "the 32-bit word of RV64 instruction NAME (src/isa/rv64) with FIELDS (:field value ...) filled"
  (let* ((i (rv64-enc-insn name)) (parts nil))
    (loop for (k v) on fields by #'cddr
          do (let ((f (find (symbol-name k) (insn-fields i) :key (lambda (f) (symbol-name (first f))) :test #'string=)))
               (unless f
                 (error "rv64w: ~S has no field ~S (its fields: ~S)" name k (mapcar #'first (insn-fields i))))
               (push `(ash (logand ,v ,(1- (ash 1 (third f)))) ,(second f)) parts)))
    `(logior ,(insn-match i) ,@(nreverse parts))))

(defun rec-rv64 (w)
  "append the 32-bit RISC-V instruction word W, little-endian"
  (declare (type u64 w))
  (dotimes (k 4) (setf (aref *rec-code* (+ *rec-pos* k)) (ldb (byte 8 (* 8 k)) w)))
  (setq *rec-pos* (+ *rec-pos* 4))
  nil)

(defconstant +rv64-zr+ 0 "x0 (zero)")
(defconstant +rv64-ra+ 1 "x1 (ra)")
(defconstant +rv64-sp+ 2 "x2 (sp)")
(defconstant +rv64-ip0+ 5 "x5 (t0): emitter scratch 0")
(defconstant +rv64-ip1+ 6 "x6 (t1): emitter scratch 1")
(defconstant +rv64-a0+ 10 "x10 (a0): first integer argument and return register")
(defconstant +rv64-a1+ 11 "x11 (a1): second integer argument register")
(defconstant +rv64-a2+ 12 "x12 (a2): third integer argument register")

;;; ---- RISC-V S-type, B-type and J-type immediate packing ([RVUNPRIV] Fig 2.4) ------------------------

(defmacro rv64-store (insn rs2 rs1 imm)
  "encode an S-type store (sb/sh/sw/sd/fsw/fsd) with signed 12-bit offset IMM"
  (let ((vi (gensym "IMM")))
    `(let ((,vi ,imm))
       (declare (type u64 ,vi))
       (rv64w ,insn :rs2 ,rs2 :rs1 ,rs1 :imm12hi (ldb (byte 7 5) ,vi) :imm12lo (ldb (byte 5 0) ,vi)))))

(defmacro rv64-fstore (insn fs2 rs1 imm)
  "encode an FP S-type store (fsw/fsd) with signed 12-bit offset IMM"
  (let ((vi (gensym "IMM")))
    `(let ((,vi ,imm))
       (declare (type u64 ,vi))
       (rv64w ,insn :fs2 ,fs2 :rs1 ,rs1 :imm12hi (ldb (byte 7 5) ,vi) :imm12lo (ldb (byte 5 0) ,vi)))))

(defun rv64-bimm-hi (d)
  (declare (type u64 d))
  (logior (ash (ldb (byte 1 12) d) 6) (ldb (byte 6 5) d)))

(defun rv64-bimm-lo (d)
  (declare (type u64 d))
  (logior (ash (ldb (byte 4 1) d) 1) (ldb (byte 1 11) d)))

(defun rv64-jimm (d)
  (declare (type u64 d))
  (logior (ash (ldb (byte 1 20) d) 19)
          (ash (ldb (byte 10 1) d) 9)
          (ash (ldb (byte 1 11) d) 8)
          (ldb (byte 8 12) d)))

(defmacro rv64-branch (insn rs1 rs2 d)
  "encode a B-type branch (beq/bne/blt/bge/bltu/bgeu) with signed byte offset D"
  (let ((vd (gensym "D")))
    `(let ((,vd ,d))
       (declare (type u64 ,vd))
       (rv64w ,insn :rs1 ,rs1 :rs2 ,rs2 :bimm12hi (rv64-bimm-hi ,vd) :bimm12lo (rv64-bimm-lo ,vd)))))

(defun rec-rv64-jal (rd d)
  "emit JAL RD, D (signed byte offset)"
  (declare (type u8 rd) (type u64 d))
  (rec-rv64 (rv64w jal :rd rd :jimm20 (rv64-jimm d)))
  nil)

;;; ---- moves and 64-bit constant materialization ------------------------------------------------------

(defun rec-mov (dst src)
  "host register DST = SRC (ADDI rd, rs1, 0)"
  (declare (type u8 dst src))
  (unless (= dst src)
    (rec-rv64 (rv64w addi :rd dst :rs1 src :imm12 0)))
  nil)

(defun rec-rv64-imm32 (r v)
  "materialize sign-extended 32-bit value V into register R in 1 or 2 instructions"
  (declare (type u8 r) (type u64 v))
  (let ((lo (wrap 64 (sext 12 (ldb (byte 12 0) v)))))
    (declare (type u64 lo))
    (if (= (wrap 64 (sext 32 v)) lo)
        (rec-rv64 (rv64w addi :rd r :rs1 +rv64-zr+ :imm12 (ldb (byte 12 0) lo)))
        (let ((hi (wrap 32 (- (wrap 32 v) (wrap 32 lo)))))
          (declare (type u32 hi))
          (rec-rv64 (rv64w lui :rd r :imm20 (ldb (byte 20 12) hi)))
          (when (/= (ldb (byte 12 0) lo) 0)
            (rec-rv64 (rv64w addiw :rd r :rs1 r :imm12 (ldb (byte 12 0) lo)))))))
  nil)

(defun rec-mov-imm (r v)
  "materialize any 64-bit value V into register R without clobbering any other register"
  (declare (type u8 r) (type u64 v))
  (if (= v (wrap 64 (sext 32 v)))
      (rec-rv64-imm32 r v)
      (let* ((c0 (wrap 64 (sext 12 (ldb (byte 12 0) v))))
             (r1 (wrap 64 (ash (sext 64 (wrap 64 (- v c0))) -12)))
             (c1 (wrap 64 (sext 12 (ldb (byte 12 0) r1))))
             (r2 (wrap 64 (ash (sext 64 (wrap 64 (- r1 c1))) -12)))
             (c2 (wrap 64 (sext 12 (ldb (byte 12 0) r2))))
             (r3 (wrap 64 (ash (sext 64 (wrap 64 (- r2 c2))) -12))))
        (declare (type u64 c0 r1 c1 r2 c2 r3))
        (rec-rv64-imm32 r r3)
        (rec-rv64 (rv64w slli :rd r :rs1 r :shamtd 12))
        (when (/= (ldb (byte 12 0) c2) 0)
          (rec-rv64 (rv64w addi :rd r :rs1 r :imm12 (ldb (byte 12 0) c2))))
        (rec-rv64 (rv64w slli :rd r :rs1 r :shamtd 12))
        (when (/= (ldb (byte 12 0) c1) 0)
          (rec-rv64 (rv64w addi :rd r :rs1 r :imm12 (ldb (byte 12 0) c1))))
        (rec-rv64 (rv64w slli :rd r :rs1 r :shamtd 12))
        (when (/= (ldb (byte 12 0) c0) 0)
          (rec-rv64 (rv64w addi :rd r :rs1 r :imm12 (ldb (byte 12 0) c0))))))
  nil)

;;; ---- state and guest memory accesses ----------------------------------------------------------------

(defun rec-rv64-base-mem (size load r base off)
  "load (LOAD 1, zero-extended) or store SIZE bytes (1/2/4/8) of register R at [BASE + OFF]"
  (declare (type u8 size load r base) (type u32 off))
  (if (< off 2048)
      (rec-rv64
       (if (= load 1)
           (case size
             (1 (rv64w lbu :rd r :rs1 base :imm12 off))
             (2 (rv64w lhu :rd r :rs1 base :imm12 off))
             (4 (rv64w lwu :rd r :rs1 base :imm12 off))
             (t (rv64w ld  :rd r :rs1 base :imm12 off)))
           (case size
             (1 (rv64-store sb r base off))
             (2 (rv64-store sh r base off))
             (4 (rv64-store sw r base off))
             (t (rv64-store sd r base off)))))
      (let ((addr (if (and (= load 0) (= r +rv64-ip0+)) +rv64-ip1+ +rv64-ip0+)))
        (declare (type u8 addr))
        (rec-mov-imm addr off)
        (rec-rv64 (rv64w add :rd addr :rs1 base :rs2 addr))
        (rec-rv64-base-mem size load r addr 0)))
  nil)

(defun rec-rv64-ctx (size load r off)
  "load or store SIZE bytes (1/2/4/8) of register R at [context + OFF]"
  (declare (type u8 size load r) (type u32 off))
  (rec-rv64-base-mem size load r (rec-reg :context) off))

(defmacro rv64-narrow (dst src width)
  "zero-extend SRC's low WIDTH bits into DST"
  (let ((vd (gensym "D")) (vs (gensym "S")) (vw (gensym "W")))
    `(let ((,vd ,dst) (,vs ,src) (,vw ,width))
       (declare (type u8 ,vd ,vs ,vw))
       (if (>= ,vw 64)
           (rec-mov ,vd ,vs)
           (progn
             (rec-rv64 (rv64w slli :rd ,vd :rs1 ,vs :shamtd (- 64 ,vw)))
             (rec-rv64 (rv64w srli :rd ,vd :rs1 ,vd :shamtd (- 64 ,vw))))))))

(defmacro rv64-insert (dst src pos width)
  "insert SRC's low WIDTH bits into DST starting at bit POS (DST =/= +rv64-ip1+, SRC =/= +rv64-ip1+)"
  (let ((vd (gensym "D")) (vs (gensym "S")) (vp (gensym "P")) (vw (gensym "W")))
    `(let* ((,vd ,dst) (,vs ,src) (,vp ,pos) (,vw ,width)
            (mask (ash (1- (ash 1 ,vw)) ,vp)))
       (declare (type u8 ,vd ,vs ,vp ,vw) (type u64 mask))
       (rec-mov-imm +rv64-ip1+ (wrap 64 (lognot mask)))
       (rec-rv64 (rv64w and :rd ,vd :rs1 ,vd :rs2 +rv64-ip1+))
       (rec-rv64 (rv64w slli :rd +rv64-ip1+ :rs1 ,vs :shamtd (- 64 ,vw)))
       (rec-rv64 (rv64w srli :rd +rv64-ip1+ :rs1 +rv64-ip1+ :shamtd (- 64 ,vw ,vp)))
       (rec-rv64 (rv64w or :rd ,vd :rs1 ,vd :rs2 +rv64-ip1+)))))

(define-rec-state rec-rv64-ctx rv64-narrow rv64-insert +rv64-ip0+ +rv64-ip1+)

(defun rec-rv64-mem (load width r addr)
  "load (LOAD 1, zero-extended) or store WIDTH bits (8/16/32/64) of R at [membase + ADDR]"
  (declare (type u8 load width r addr))
  (rec-rv64 (rv64w add :rd +rv64-ip0+ :rs1 (rec-reg :membase) :rs2 addr))
  (rec-rv64-base-mem (case width (8 1) (16 2) (32 4) (t 8)) load r +rv64-ip0+ 0)
  nil)

(defmacro define-rec-wide-space (state)
  "STATE's memory, the wide space, for RV64 recompiled code (DEFMEM :space with no :slot)"
  (let ((m (core::find-mem state)))
    (unless (and (getf m :space) (null (getf m :slot)))
      (error "define-rec-wide-space: ~S's memory is not the wide space (DEFMEM :space with no :slot): ~S"
             state m))
    `(progn
       (defun rec-rv64-space (load width r addr)
         "load (LOAD 1) or store WIDTH bits of register R at [membase + ADDR]"
         (declare (type u8 load width r addr))
         (rec-rv64-mem load width r addr))
       (defun rec-space-stored (addr nbytes)
         (declare (type u8 addr nbytes) (ignore addr nbytes))
         nil)
       (defun rec-space-store-check ()
         nil))))

;;; ---- branches inside the block ----------------------------------------------------------------------

(defun rec-emit-jmp (target)
  "unconditional jump to TARGET offset in *rec-code*"
  (declare (type u32 target))
  (rec-rv64-jal +rv64-zr+ (wrap 64 (- target *rec-pos*))))

(defun rec-patch-rel32 (at)
  "patch the JAL (opcode #x6F) or B-type branch (opcode #x63) ending at AT to branch to *rec-pos*"
  (declare (type u32 at))
  (let* ((p (- at 4))
         (w (logior (aref *rec-code* p) (ash (aref *rec-code* (+ p 1)) 8)
                    (ash (aref *rec-code* (+ p 2)) 16) (ash (aref *rec-code* (+ p 3)) 24)))
         (d (wrap 64 (- *rec-pos* p)))
         (opc (logand w #x7F)))
    (declare (type u32 p) (type u64 w d) (type u8 opc))
    (setq w (if (= opc #x6F)
                (logior (logand w #x00000FFF) (ash (rv64-jimm d) 12))
                (logior (logand w #x01FFF07F)
                        (ash (rv64-bimm-hi d) 25)
                        (ash (rv64-bimm-lo d) 7))))
    (dotimes (k 4) (setf (aref *rec-code* (+ p k)) (ldb (byte 8 (* 8 k)) w))))
  nil)

(defmacro rv64-skip () '(rec-rv64-jal +rv64-zr+ 0))

;;; ---- the frame (LP64D, 16-byte aligned 112-byte frame saving ra + s0..s11) --------------------------

(defun rec-choose-saved ()
  "fixed frame saves ra and all twelve callee-saved GPRs s0..s11 (13 words -> 112 bytes)"
  (setq *rec-npush* 0)
  nil)

(defun rec-emit-pops ()
  "restore ra and s0..s11 and release the 112-byte stack frame"
  (rec-rv64 (rv64w ld :rd 1  :rs1 +rv64-sp+ :imm12 0))
  (rec-rv64 (rv64w ld :rd 8  :rs1 +rv64-sp+ :imm12 8))
  (rec-rv64 (rv64w ld :rd 9  :rs1 +rv64-sp+ :imm12 16))
  (dotimes (k 10)
    (rec-rv64 (rv64w ld :rd (+ 18 k) :rs1 +rv64-sp+ :imm12 (+ 24 (* 8 k)))))
  (rec-rv64 (rv64w addi :rd +rv64-sp+ :rs1 +rv64-sp+ :imm12 112))
  nil)

(defun rec-emit-epilogue ()
  (rec-emit-pops)
  (rec-rv64 (rv64w jalr :rd +rv64-zr+ :rs1 +rv64-ra+ :imm12 0))
  nil)

(defun rec-emit-prologue ()
  "-> the entry offset. Exit epilogue is placed at offset 0 so early exits jump to *rec-exit*."
  (setq *rec-pos* 0 *rec-dirty* 0 *rec-exit* 0 *rec-npc-set* 0 *rec-aot-nrel* 0 *rec-aot-ended* 0
        *rec-npool* 0 *rec-nfix* 0 *rec-scold-n* 0)
  (rec-choose-saved)
  (rec-emit-epilogue)
  (let ((entry *rec-pos*))
    (declare (type u32 entry))
    (rec-rv64 (rv64w addi :rd +rv64-sp+ :rs1 +rv64-sp+ :imm12 (ldb (byte 12 0) -112)))
    (rec-rv64 (rv64-store sd 1  +rv64-sp+ 0))
    (rec-rv64 (rv64-store sd 8  +rv64-sp+ 8))
    (rec-rv64 (rv64-store sd 9  +rv64-sp+ 16))
    (dotimes (k 10)
      (rec-rv64 (rv64-store sd (+ 18 k) +rv64-sp+ (+ 24 (* 8 k)))))
    (rec-mov (rec-reg :context) +rv64-a0+)
    (rec-mov (rec-reg :membase) +rv64-a1+)
    (if (= *rec-aot-frame* 1) (rec-load-hot) (rec-load-hot-entry))
    (rec-emit-entry-facts)
    (when (= *rec-aot-frame* 1)
      (setq *rec-aot-inner* *rec-pos* *rec-dirty* (1- (ash 1 *rec-nalias*))))
    entry))

(defun rec-cell-repatch (cell)
  "RV64 currently exits to the run loop rather than embedding a link cell address"
  (declare (type u32 cell) (ignore cell))
  nil)

(defun rec-emit-link (n cost)
  (declare (type u32 n cost) (ignore cost))
  (rec-mov-imm +rv64-a0+ n)
  (rec-emit-epilogue)
  nil)

;;; ---- scalar host protocol, exits, traps, seeds and calls --------------------------------------------

(define-rec-scalar-host)
(define-rec-block-exit 10 rv64-skip)

(defun rec-seed-check (off mask set)
  "test masked field at [context + OFF]; branch if not equal to seed (SET 1: all ones, SET 0: all zeros) -> patch pos"
  (declare (type u32 off mask) (type u8 set))
  (rec-flush-dirty)
  (rec-rv64-ctx 4 1 +rv64-ip1+ off)
  (rec-mov-imm +rv64-ip0+ mask)
  (rec-rv64 (rv64w and :rd +rv64-ip1+ :rs1 +rv64-ip1+ :rs2 +rv64-ip0+))
  (if (= set 1)
      (rec-rv64 (rv64-branch bne +rv64-ip1+ +rv64-ip0+ 0))
      (rec-rv64 (rv64-branch bne +rv64-ip1+ +rv64-zr+ 0)))
  *rec-pos*)

(defun rec-trap-check (r)
  "branch to fallback when low 32 bits of R /= 0 -> patch pos"
  (declare (type u8 r))
  (rec-rv64 (rv64w addiw :rd +rv64-ip0+ :rs1 r :imm12 0))
  (rec-rv64 (rv64-branch bne +rv64-ip0+ +rv64-zr+ 0))
  *rec-pos*)

(defun rec-cond-skip (r)
  "branch past instruction body when low 32 bits of R = 0 -> patch pos"
  (declare (type u8 r))
  (rec-rv64 (rv64w addiw :rd +rv64-ip0+ :rs1 r :imm12 0))
  (rec-rv64 (rv64-branch beq +rv64-ip0+ +rv64-zr+ 0))
  *rec-pos*)

(defun rec-slot-mask-update (off clear-mask or-val)
  "update 32-bit state slot at OFF: clear CLEAR-MASK and OR in OR-VAL"
  (declare (type u32 off clear-mask or-val))
  (rec-rv64-ctx 4 1 +rv64-ip1+ off)
  (rec-mov-imm +rv64-ip0+ (wrap 32 (lognot clear-mask)))
  (rec-rv64 (rv64w and :rd +rv64-ip1+ :rs1 +rv64-ip1+ :rs2 +rv64-ip0+))
  (when (/= or-val 0)
    (rec-mov-imm +rv64-ip0+ or-val)
    (rec-rv64 (rv64w or :rd +rv64-ip1+ :rs1 +rv64-ip1+ :rs2 +rv64-ip0+)))
  (rec-rv64-ctx 4 0 +rv64-ip1+ off)
  nil)

(defun rec-emit-entry-call (addr kind)
  "call runtime entry ADDR: AUIPC ra + JALR ra (noted as KIND for R_RISCV_CALL_PLT) in AOT mode, else imm64 + JALR"
  (declare (type u64 addr) (type u8 kind))
  (if (= *rec-aot* 1)
      (progn (rec-rv64 (rv64w auipc :rd +rv64-ra+ :imm20 0))
             (rec-aot-note addr kind)
             (rec-rv64 (rv64w jalr :rd +rv64-ra+ :rs1 +rv64-ra+ :imm12 0)))
      (progn (rec-mov-imm +rv64-ip0+ addr)
             (rec-rv64 (rv64w jalr :rd +rv64-ra+ :rs1 +rv64-ip0+ :imm12 0))))
  nil)

(defun rec-rv64-save-args (nargs a0 a1 a2 a3 a4)
  (declare (type u8 nargs a0 a1 a2 a3 a4))
  (rec-rv64 (rv64w addi :rd +rv64-sp+ :rs1 +rv64-sp+ :imm12 (ldb (byte 12 0) -48)))
  (dotimes (k nargs)
    (rec-rv64 (rv64-store sd (rec-call-arg-reg k a0 a1 a2 a3 a4) +rv64-sp+ (* 8 k))))
  nil)

(defun rec-rv64-restore-args (nargs)
  (declare (type u8 nargs))
  (dotimes (k nargs)
    (rec-rv64 (rv64w ld :rd (+ +rv64-a1+ k) :rs1 +rv64-sp+ :imm12 (* 8 k))))
  (rec-rv64 (rv64w addi :rd +rv64-sp+ :rs1 +rv64-sp+ :imm12 48))
  nil)

(defun rec-rv64-step-continues ()
  "branch past early exit if C bool return in a0 (low byte) is 0 -> patch pos"
  (rec-rv64 (rv64w andi :rd +rv64-ip0+ :rs1 +rv64-a0+ :imm12 #xFF))
  (rec-rv64 (rv64-branch beq +rv64-ip0+ +rv64-zr+ 0))
  *rec-pos*)

(defun rec-rv64-mask-clear (exit-off exit-mask)
  (declare (type u32 exit-off exit-mask))
  (rec-rv64-ctx 4 1 +rv64-ip1+ exit-off)
  (rec-mov-imm +rv64-ip0+ exit-mask)
  (rec-rv64 (rv64w and :rd +rv64-ip1+ :rs1 +rv64-ip1+ :rs2 +rv64-ip0+))
  (rec-rv64 (rv64-branch beq +rv64-ip1+ +rv64-zr+ 0))
  *rec-pos*)

(define-rec-scalar-calls 10 11 12 10 rec-rv64-save-args rec-rv64-restore-args rec-rv64-step-continues rec-rv64-mask-clear)

;;; ---- ahead-of-time host hooks (aot.lisp) ------------------------------------------------------------

(defun rec-rv64-aot-addr (r sym)
  "register R = address of SYM via AUIPC (noted kind 4 for R_RISCV_PCREL_HI20/LO12_I) + ADDI"
  (declare (type u8 r) (type u32 sym))
  (rec-rv64 (rv64w auipc :rd r :imm20 0))
  (rec-aot-note sym 4)
  (rec-rv64 (rv64w addi :rd r :rs1 r :imm12 0))
  nil)

(defun rec-aot-patch-branch (w at target)
  "patch RV64 AUIPC/JALR (+/-2 GiB), JAL (+/-1 MiB), or B-type (+/-4 KiB) word W at AT to TARGET -> u64 (bit 32 = overflow)"
  (declare (type u64 w) (type u32 at target))
  (let ((op (logand w #x7F)))
    (declare (type u8 op))
    (cond ((= op #x17)
           ;; AUIPC (first half of AUIPC + JALR +-2 GiB jump pair)
           (let ((d (wrap 64 (- target at))))
             (declare (type u64 d))
             (if (and (>= d #x7FFFF800) (< d #xFFFFFFFF80000000))
                 (ash 1 32)
                 (logior (logand w #x00000FFF) (ash (ldb (byte 20 12) (+ d #x800)) 12)))))
          ((= op #x67)
           ;; JALR (second half of AUIPC + JALR +-2 GiB jump pair; AUIPC sits at AT - 4)
           (let ((d (wrap 64 (- target (- at 4)))))
             (declare (type u64 d))
             (if (and (>= d #x7FFFF800) (< d #xFFFFFFFF80000000))
                 (ash 1 32)
                 (logior (logand w #x000FFFFF) (ash (ldb (byte 12 0) d) 20)))))
          (t
           (let* ((jal (= op #x6F))
                  (far (if (>= target at) (- target at) (- at target)))
                  (room (if jal #x100000 #x1000))
                  (d (wrap 64 (- target at))))
             (declare (type u64 far room d))
             (if (or (> far room) (and (= far room) (>= target at)))
                 (ash 1 32)
                 (if jal
                     (logior (logand w #x00000FFF) (ash (rv64-jimm d) 12))
                     (logior (logand w #x01FFF07F)
                             (ash (rv64-bimm-hi d) 25)
                             (ash (rv64-bimm-lo d) 7)))))))))

(defun rec-aot-emit-jump (pc kind)
  "emit an unconditional AUIPC t0 + JALR x0, t0 (+/-2 GiB) jump to PC noted as KIND"
  (declare (type u64 pc) (type u8 kind))
  (rec-rv64 (rv64w auipc :rd +rv64-ip0+ :imm20 0))
  (rec-aot-note pc kind)
  (rec-rv64 (rv64w jalr :rd +rv64-zr+ :rs1 +rv64-ip0+ :imm12 0))
  (rec-aot-note pc kind)
  nil)

(defun rec-aot-cmp-npc-jne (pc)
  "compare stored next pc (t1 = +rv64-ip1+) with PC; branch if not equal -> patch pos"
  (declare (type u64 pc))
  (rec-mov-imm +rv64-ip0+ pc)
  (rec-rv64 (rv64-branch bne +rv64-ip1+ +rv64-ip0+ 0))
  *rec-pos*)

(defun rec-aot-emit-branch-z (reg nz target kind)
  "branch directly to TARGET (noted as KIND) when REG /= 0 (NZ = 1) or REG = 0 (NZ = 0), using
   branch-around-JAL (+/-1 MiB reach)"
  (declare (type u8 reg nz kind) (type u64 target))
  (rec-rv64 (if (= nz 1)
                (rv64-branch beq reg +rv64-zr+ 8)
                (rv64-branch bne reg +rv64-zr+ 8)))
  (rec-rv64-jal +rv64-zr+ 0)
  (rec-aot-note target kind)
  nil)

(defun rec-aot-emit-branch-z-skip (reg nz)
  "emit a skip branch when REG /= 0 (NZ = 1) or REG = 0 (NZ = 0) -> patch pos"
  (declare (type u8 reg nz))
  (rec-rv64 (if (= nz 1)
                (rv64-branch bne reg +rv64-zr+ 0)
                (rv64-branch beq reg +rv64-zr+ 0)))
  *rec-pos*)

(defun rec-aot-emit-indirect-link (base ncode table-sym text-sym ctx-arg mem-arg)
  "emit inline dense-table tail-jump on the stored next pc (t1 = +rv64-ip1+)"
  (declare (type u64 base ncode) (type u32 table-sym text-sym) (type u8 ctx-arg mem-arg))
  ;; ip0 = npc - base; if (unsigned)ip0 >= 8*ncode -> past
  (rec-mov-imm +rv64-ip0+ base)
  (rec-rv64 (rv64w sub :rd +rv64-ip0+ :rs1 +rv64-ip1+ :rs2 +rv64-ip0+))
  (rec-mov-imm 7 (* 8 ncode))
  (rec-rv64 (rv64-branch bgeu +rv64-ip0+ 7 0))
  (let ((past *rec-pos*) (none 0))
    (declare (type u32 past none))
    ;; ip0 = (ip0 >> 3) << 2 = word index * 4
    (rec-rv64 (rv64w srli :rd +rv64-ip0+ :rs1 +rv64-ip0+ :shamtd 3))
    (rec-rv64 (rv64w slli :rd +rv64-ip0+ :rs1 +rv64-ip0+ :shamtd 2))
    (rec-rv64-aot-addr 7 table-sym)
    (rec-rv64 (rv64w add :rd 7 :rs1 7 :rs2 +rv64-ip0+))
    (rec-rv64 (rv64w lwu :rd 7 :rs1 7 :imm12 0))
    (rec-rv64 (rv64-branch beq 7 +rv64-zr+ 0))
    (setq none *rec-pos*)
    (rec-rv64-aot-addr +rv64-ip0+ text-sym)
    (rec-rv64 (rv64w add :rd +rv64-ip0+ :rs1 +rv64-ip0+ :rs2 7))
    (rec-rv64 (rv64w addi :rd +rv64-ip0+ :rs1 +rv64-ip0+ :imm12 (ldb (byte 12 0) -1)))
    (rec-mov ctx-arg (rec-reg :context))
    (rec-mov mem-arg (rec-reg :membase))
    (rec-emit-pops)
    (rec-rv64 (rv64w jalr :rd +rv64-zr+ :rs1 +rv64-ip0+ :imm12 0))
    (rec-patch-rel32 past)
    (rec-patch-rel32 none))
  nil)

(defun rec-rv64-aot-atomic-subword (op wc rd)
  "8-bit (WC 0) or 16-bit (WC 1) atomic RMW/CAS via 32-bit aligned LR.W/SC.W loop; addr in ip0, rb in a4"
  (declare (type u8 op wc rd))
  (let ((bits (if (= wc 0) 8 16))
        (mask (if (= wc 0) #xFF #xFFFF)))
    (declare (type u8 bits) (type u32 mask))
    ;; a1 (x11) = aligned word addr, a2 (x12) = bit shift, a3 (x13) = shifted mask, a4 (x14) = shifted rb
    (rec-rv64 (rv64w andi :rd 11 :rs1 +rv64-ip0+ :imm12 (ldb (byte 12 0) -4)))
    (rec-rv64 (rv64w andi :rd 12 :rs1 +rv64-ip0+ :imm12 3))
    (rec-rv64 (rv64w slli :rd 12 :rs1 12 :shamtd 3))
    (rec-mov-imm 13 mask)
    (rec-rv64 (rv64w and :rd 14 :rs1 14 :rs2 13))
    (rec-rv64 (rv64w sll :rd 14 :rs1 14 :rs2 12))
    (when (= op #x24)
      (rec-load-gpr 15 rd)
      (rec-rv64 (rv64w and :rd 15 :rs1 15 :rs2 13))
      (rec-rv64 (rv64w sll :rd 15 :rs1 15 :rs2 12)))
    (rec-rv64 (rv64w sll :rd 13 :rs1 13 :rs2 12))
    ;; a6 (x16) = ~shifted_mask
    (rec-rv64 (rv64w xori :rd 16 :rs1 13 :imm12 (ldb (byte 12 0) -1)))
    (let ((again *rec-pos*) (differ 0))
      (declare (type u32 again differ))
      (rec-rv64 (rv64w lr.w :aq 1 :rl 1 :rs1 11 :rd +rv64-ip1+))
      ;; a7 (x17) = old lane bits (shifted)
      (rec-rv64 (rv64w and :rd 17 :rs1 +rv64-ip1+ :rs2 13))
      (when (= op #x24)
        (rec-rv64 (rv64-branch bne 17 15 0))
        (setq differ *rec-pos*))
      ;; t2 (x7) = new 32-bit word
      (cond ((or (= op #x24) (= op #x29))
             (rec-rv64 (rv64w and :rd 7 :rs1 +rv64-ip1+ :rs2 16))
             (rec-rv64 (rv64w or  :rd 7 :rs1 7 :rs2 14)))
            ((= op #x25)
             (rec-rv64 (rv64w add :rd 7 :rs1 17 :rs2 14))
             (rec-rv64 (rv64w and :rd 7 :rs1 7 :rs2 13))
             (rec-rv64 (rv64w and :rd +rv64-ip1+ :rs1 +rv64-ip1+ :rs2 16))
             (rec-rv64 (rv64w or  :rd 7 :rs1 +rv64-ip1+ :rs2 7)))
            ((= op #x26)
             (rec-rv64 (rv64w or  :rd 7 :rs1 14 :rs2 16))
             (rec-rv64 (rv64w and :rd 7 :rs1 +rv64-ip1+ :rs2 7)))
            ((= op #x27)
             (rec-rv64 (rv64w or  :rd 7 :rs1 +rv64-ip1+ :rs2 14)))
            (t
             (rec-rv64 (rv64w xor :rd 7 :rs1 +rv64-ip1+ :rs2 14))))
      (rec-rv64 (rv64w sc.w :aq 1 :rl 1 :rs2 7 :rs1 11 :rd +rv64-a0+))
      (rec-rv64 (rv64-branch bne +rv64-a0+ +rv64-zr+ (wrap 64 (- again *rec-pos*))))
      (when (= op #x24) (rec-patch-rel32 differ)))
    (rec-rv64 (rv64w srl :rd +rv64-ip1+ :rs1 17 :rs2 12))
    (rv64-narrow +rv64-ip1+ +rv64-ip1+ bits)
    (rec-store-gpr rd +rv64-ip1+))
  nil)

(defun rec-aot-emit-atomic (op wc rd ra rb)
  "emit RV64A sequentially-consistent atomic (cas/amoadd/amoand/amoor/amoxor/amoxchg/fence) with state flushed"
  (declare (type u8 op wc rd ra rb))
  (if (= op #x2A)
      (rec-rv64 (rv64w fence :fm 0 :pred 3 :succ 3 :rs1 0 :rd 0))
      (progn
        (rec-load-gpr +rv64-ip0+ ra)
        (rec-rv64 (rv64w add :rd +rv64-ip0+ :rs1 (rec-reg :membase) :rs2 +rv64-ip0+))
        (rec-load-gpr 14 rb)
        (if (< wc 2)
            (rec-rv64-aot-atomic-subword op wc rd)
            (progn
              (cond ((= op #x24)
                     (rec-load-gpr 15 rd)
                     (when (= wc 2) (rec-rv64 (rv64w addiw :rd 15 :rs1 15 :imm12 0)))
                     (let ((again *rec-pos*) (differ 0))
                       (declare (type u32 again differ))
                       (rec-rv64 (if (= wc 2)
                                     (rv64w lr.w :aq 1 :rl 1 :rs1 +rv64-ip0+ :rd +rv64-ip1+)
                                     (rv64w lr.d :aq 1 :rl 1 :rs1 +rv64-ip0+ :rd +rv64-ip1+)))
                       (rec-rv64 (rv64-branch bne +rv64-ip1+ 15 0))
                       (setq differ *rec-pos*)
                       (rec-rv64 (if (= wc 2)
                                     (rv64w sc.w :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-a0+)
                                     (rv64w sc.d :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-a0+)))
                       (rec-rv64 (rv64-branch bne +rv64-a0+ +rv64-zr+ (wrap 64 (- again *rec-pos*))))
                       (rec-patch-rel32 differ)))
                    ((= wc 2)
                     (rec-rv64 (case op
                                 (#x25 (rv64w amoadd.w  :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (#x26 (rv64w amoand.w  :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (#x27 (rv64w amoor.w   :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (#x28 (rv64w amoxor.w  :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (t    (rv64w amoswap.w :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+)))))
                    (t
                     (rec-rv64 (case op
                                 (#x25 (rv64w amoadd.d  :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (#x26 (rv64w amoand.d  :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (#x27 (rv64w amoor.d   :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (#x28 (rv64w amoxor.d  :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))
                                 (t    (rv64w amoswap.d :aq 1 :rl 1 :rs2 14 :rs1 +rv64-ip0+ :rd +rv64-ip1+))))))
              (when (= wc 2) (rv64-narrow +rv64-ip1+ +rv64-ip1+ 32))
              (rec-store-gpr rd +rv64-ip1+)))))
  nil)

(defun rec-rv64-aot-fp-ctx (load double f g)
  "FLW/FLD or FSD of F<F> at guest register G's slot in the state"
  (declare (type u8 load double f) (type u16 g))
  (let ((off (rec-gpr-off g)) (c (rec-reg :context)))
    (declare (type u32 off) (type u8 c))
    (if (< off 2048)
        (rec-rv64 (if (= load 1)
                      (if (= double 1)
                          (rv64w fld :fd f :rs1 c :imm12 off)
                          (rv64w flw :fd f :rs1 c :imm12 off))
                      (rv64-fstore fsd f c off)))
        (progn
          (rec-mov-imm +rv64-ip0+ off)
          (rec-rv64 (rv64w add :rd +rv64-ip0+ :rs1 c :rs2 +rv64-ip0+))
          (rec-rv64 (if (= load 1)
                        (if (= double 1)
                            (rv64w fld :fd f :rs1 +rv64-ip0+ :imm12 0)
                            (rv64w flw :fd f :rs1 +rv64-ip0+ :imm12 0))
                        (rv64-fstore fsd f +rv64-ip0+ 0))))))
  nil)

(defun rec-aot-hcall-fp-arg (double v g)
  "load float (DOUBLE 0) or double (DOUBLE 1) argument V (fa0..fa7 = f10..f17) from guest register G"
  (declare (type u8 double v) (type u16 g))
  (rec-rv64-aot-fp-ctx 1 double (+ 10 v) g))

(defun rec-aot-hcall-ret-fp (double g)
  "store float (DOUBLE 0) or double (DOUBLE 1) return value (fa0 = f10) into guest register G"
  (declare (type u8 double) (type u16 g))
  (if (= double 1)
      (rec-rv64-aot-fp-ctx 0 1 10 g)
      (progn (rec-rv64 (rv64w fmv.x.w :rd +rv64-a0+ :fs1 10))
             (rv64-narrow +rv64-a0+ +rv64-a0+ 32)
             (rec-store-gpr g +rv64-a0+)))
  nil)

(defun rec-aot-extend-ret (kind)
  "extend narrow integer return in a0 (x10) to 64 bits: KIND 0=s8 1=u8 2=s16 3=u16 4=s32 5=u32"
  (declare (type u8 kind))
  (case kind
    (0 (rec-rv64 (rv64w slli :rd +rv64-a0+ :rs1 +rv64-a0+ :shamtd 56))
       (rec-rv64 (rv64w srai :rd +rv64-a0+ :rs1 +rv64-a0+ :shamtd 56)))
    (1 (rec-rv64 (rv64w andi :rd +rv64-a0+ :rs1 +rv64-a0+ :imm12 #xFF)))
    (2 (rec-rv64 (rv64w slli :rd +rv64-a0+ :rs1 +rv64-a0+ :shamtd 48))
       (rec-rv64 (rv64w srai :rd +rv64-a0+ :rs1 +rv64-a0+ :shamtd 48)))
    (3 (rv64-narrow +rv64-a0+ +rv64-a0+ 16))
    (4 (rec-rv64 (rv64w addiw :rd +rv64-a0+ :rs1 +rv64-a0+ :imm12 0)))
    (5 (rv64-narrow +rv64-a0+ +rv64-a0+ 32)))
  nil)

(defun rec-aot-emit-thunk ()
  "emit the RV64 LP64D C-to-CBC thunk into *rec-code* (saves a0..a5 and fa0..fa7, calls cbc_aot_call)"
  (setq *rec-pos* 0 *rec-aot-nrel* 0)
  (rec-rv64 (rv64w addi :rd +rv64-sp+ :rs1 +rv64-sp+ :imm12 (ldb (byte 12 0) -128)))
  (rec-rv64 (rv64-store sd +rv64-ra+ +rv64-sp+ 0))
  (dotimes (k 6)
    (rec-rv64 (rv64-store sd (+ 10 k) +rv64-sp+ (+ 16 (* 8 k)))))
  (dotimes (k 8)
    (rec-rv64 (rv64-fstore fsd (+ 10 k) +rv64-sp+ (+ 64 (* 8 k)))))
  (rec-rv64-aot-addr +rv64-a0+ 0)
  (rec-rv64 (rv64w addi :rd +rv64-a1+ :rs1 +rv64-sp+ :imm12 16))
  (rec-rv64 (rv64w auipc :rd +rv64-ra+ :imm20 0))
  (rec-aot-note 0 0)
  (rec-rv64 (rv64w jalr :rd +rv64-ra+ :rs1 +rv64-ra+ :imm12 0))
  (rec-rv64 (rv64w fmv.d.x :fd 10 :rs1 +rv64-a0+))
  (rec-rv64 (rv64w ld :rd +rv64-ra+ :rs1 +rv64-sp+ :imm12 0))
  (rec-rv64 (rv64w addi :rd +rv64-sp+ :rs1 +rv64-sp+ :imm12 128))
  (rec-rv64 (rv64w jalr :rd +rv64-zr+ :rs1 +rv64-ra+ :imm12 0))
  nil)
