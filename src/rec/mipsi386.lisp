;;;; mipsi386.lisp - the VR4300 on IA-32: a register as two halves, the loads from RDRAM, a branch's link.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The IA-32 host's own part of the VR4300's glue (the shared part is
;;;; mips.lisp), with its register map (mipsi386m.lisp): the plans
;;;; (src/isel/mipsi386.lisp, VR4300-I386-VARIANTS) hold a 64-bit register
;;;; as two 32-bit halves, GPR numbers 0-31 the low ones and 32-63 the high
;;;; ones; a load from RDRAM reads them as two words.

(in-package :rec)

(defun rec-gpr-off (g)
  "the offset of guest GPR half G in the state: 0-31 a register's low word, 32-63 its high word"
  (declare (type u8 g))
  (if (< g 32)
      (+ (slot-offset isa.mips::mips isa.mips::gpr) (* 8 g))
      (+ (slot-offset isa.mips::mips isa.mips::gpr) (* 8 (- g 32)) 4)))



;;; A load from RDRAM. The machine's host map (src/sys/n64/rdram.lisp): a
;;; KSEG0 or KSEG1 address whose physical one is in RDRAM is at the host
;;; address mem + (address AND 1FFFFFFFh), its bytes in the guest's order
;;; (big-endian): ((va AND DFFFFFFFh) - 80000000h) below the RDRAM's size
;;; selects it. The block computes the address and the base's guard
;;; (REC-LOAD-ADDR, plans), tests them and the alignment, loads and swaps
;;; the bytes, and gives the word to the value's plans (REC-LOAD-VALUE);
;;; any other access (a device, a TLB-mapped or misaligned address, an
;;; address not sign-extended) is the interpreter's, called from the block
;;; (REC-STEP), as before.
(defun rec-emit-load (at i insn)
  "load INSN at AT, the block's I-th: from RDRAM natively, else through the interpreter"
  (declare (type u64 at) (type u32 i insn))
  ;; base is a displacement, [k1 + base]: the host address's 32 bits as the signed value the encoder takes
  (let ((n (rec-load-bits insn)) (base (sext 32 (host-mem-base))) (p1 0) (p2 0) (p3 0) (pj 0))
    (declare (type u32 n p1 p2 p3 pj) (type (signed-byte 32) base))
    (rec-flush-dirty)
    (setq *rec-reserved* 0)
    (rec-load-addr insn t)
    (let ((k0 (aref *rec-kept* 0)) (k1 (aref *rec-kept* 1)))
      ;; the guard, the alignment, the range
      (rec-x86 (rec-form test.r/m32.r32) k1 k1 0 0)
      (rec-x86 (rec-form je.rel32) 0 0 0 0)
      (setq p1 (- *rec-pos* 4))
      (when (> n 8)
        (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 (- (ash n -3) 1))
        (rec-x86 (rec-form jne.rel32) 0 0 0 0)
        (setq p2 (- *rec-pos* 4)))
      (rec-mov k1 k0)
      (rec-x86 (rec-form and.r/m32.imm32) 0 k1 0 #xDFFFFFFF)
      (rec-x86 (rec-form sub.r/m32.imm32) 0 k1 0 #x80000000)
      (rec-x86 (rec-form cmp.r/m32.imm32) 0 k1 0 sys.n64::*rdram-size*)
      (rec-x86 (rec-form jae.rel32) 0 0 0 0)
      (setq p3 (- *rec-pos* 4))
      ;; the bytes, big-endian
      (case n
        (8 (rec-emit-m (rec-form movzx.r32.r/m8) k0 k1 (rec-no-index) 1 base 0 0))
        (16 (rec-emit-m (rec-form movzx.r32.r/m16) k0 k1 (rec-no-index) 1 base 0 0)
            (rec-x86 (rec-form bswap.r32) 0 k0 0 0)
            (rec-x86 (rec-form shr.r/m32.imm8) 0 k0 0 16))
        (32 (rec-emit-m (rec-form mov.r32.r/m32) k0 k1 (rec-no-index) 1 base 0 0)
            (rec-x86 (rec-form bswap.r32) 0 k0 0 0))
        (t (rec-emit-m (rec-form mov.r32.r/m32) k0 k1 (rec-no-index) 1 (sext 32 (wrap 32 (+ base 4))) 0 0)
           (rec-x86 (rec-form bswap.r32) 0 k0 0 0)
           (rec-emit-m (rec-form mov.r32.r/m32) k1 k1 (rec-no-index) 1 base 0 0)
           (rec-x86 (rec-form bswap.r32) 0 k1 0 0)))
      ;; the value's plans
      (setf (aref *rec-loaded* 0) k0 (aref *rec-loaded* 1) k1)
      (setq *rec-reserved* 0)
      (rec-reserve k0)
      (when (= n 64) (rec-reserve k1))
      (rec-load-value insn t)
      (setq *rec-reserved* 0)
      (let ((dirty *rec-dirty*))
        (declare (type u64 dirty))
        (rec-x86 (rec-form jmp.rel32) 0 0 0 0)
        (setq pj (- *rec-pos* 4))
        ;; the interpreter's way; after it the aliases are what the state
        ;; holds, so the native way's dirty ones stay right
        (rec-patch32 p1)
        (when (> n 8) (rec-patch32 p2))
        (rec-patch32 p3)
        (rec-emit-fallback at i insn)
        (setq *rec-dirty* dirty))
      (rec-patch32 pj)))
  t)


(defun rec-branch-link-out (insn npc)
  "the branch's link, a static value, to its register's halves"
  (declare (type u32 insn npc))
  (let ((g (rec-branch-link-reg insn)))
    (when (and (/= g 255) (/= g 0))
      (let ((v (rec-branch-link insn npc)))
        (rec-begin-insn)
        (let ((r (rec-temp)))
          (rec-x86 (rec-form mov.r32.imm32) 0 r 0 (wrap 32 v))
          (rec-gpr-out g r)
          (rec-x86 (rec-form mov.r32.imm32) 0 r 0 (wrap 32 (ash v -32)))
          (rec-gpr-out (+ g 32) r)))))
  nil)
