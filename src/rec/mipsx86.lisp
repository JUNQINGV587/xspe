;;;; mipsx86.lisp - the VR4300 on x86-64: a register a host register, the loads from RDRAM, a branch's link.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The x86-64 host's own part of the VR4300's glue (the shared part is
;;;; mips.lisp), with its register map (mipsx86m.lisp): the plans
;;;; (src/isel/mipsx86.lisp, VR4300-X86-VARIANTS) hold a guest GPR whole in a
;;;; host register, and a load from RDRAM reads its bits at membase + the
;;;; physical address.

(in-package :rec)

(defun rec-gpr-off (g)
  "the offset of guest GPR G in the state"
  (declare (type u8 g))
  (+ (slot-offset isa.mips::mips isa.mips::gpr) (* 8 g)))

;;; A load from RDRAM. The machine's host map (src/sys/n64/rdram.lisp): a
;;; KSEG0 or KSEG1 address whose physical one is in RDRAM is at membase +
;;; (address AND 1FFFFFFFh), its bytes in the guest's order (big-endian):
;;; ((va AND DFFFFFFFh) - 80000000h) below the RDRAM's size selects it. The
;;; block computes the address (REC-LOAD-ADDR, a plan: 64 bits), tests that
;;; it is a sign-extended 32-bit address, aligned and in RDRAM, loads and
;;; swaps the bytes, and gives them to the value's plans (REC-LOAD-VALUE);
;;; any other access (a device, a TLB-mapped, 64-bit or misaligned address)
;;; is the interpreter's, called from the block (REC-STEP), as before.

(defun rec-emit-load (at i insn)
  "load INSN at AT, the block's I-th: from RDRAM natively, else through the interpreter"
  (declare (type u64 at) (type u32 i insn))
  (let ((n (rec-load-bits insn)) (p0 0) (p1 0) (p2 0) (pj 0))
    (declare (type u32 n p0 p1 p2 pj))
    (rec-flush-dirty)
    (setq *rec-reserved* 0)
    (rec-load-addr insn t)
    (let* ((k0 (aref *rec-kept* 0)) (k1 (rec-temp)))
      (declare (type u8 k0 k1))
      ;; a sign-extended 32-bit address
      (rec-x86 (rec-form movsxd.r64.r/m32) k1 k0 0 0)
      (rec-x86 (rec-form cmp.r/m64.r64) k0 k1 0 0)
      (rec-x86 (rec-form jne.rel32) 0 0 0 0)
      (setq p0 (- *rec-pos* 4))
      ;; aligned
      (when (> n 8)
        (rec-x86 (rec-form test.r/m32.imm32) 0 k0 0 (- (ash n -3) 1))
        (rec-x86 (rec-form jne.rel32) 0 0 0 0)
        (setq p1 (- *rec-pos* 4)))
      ;; in RDRAM: the 32-bit operations leave the offset zero-extended
      (rec-mov k1 k0)
      (rec-x86 (rec-form and.r/m32.imm32) 0 k1 0 #xDFFFFFFF)
      (rec-x86 (rec-form sub.r/m32.imm32) 0 k1 0 #x80000000)
      (rec-x86 (rec-form cmp.r/m32.imm32) 0 k1 0 sys.n64::*rdram-size*)
      (rec-x86 (rec-form jae.rel32) 0 0 0 0)
      (setq p2 (- *rec-pos* 4))
      ;; the bytes, big-endian, at [membase + offset]
      (case n
        (8 (rec-emit-m (rec-form movzx.r32.r/m8) k0 (rec-reg :membase) k1 1 0 0 0))
        (16 (rec-emit-m (rec-form movzx.r32.r/m16) k0 (rec-reg :membase) k1 1 0 0 0)
            (rec-x86 (rec-form bswap.r32) 0 k0 0 0)
            (rec-x86 (rec-form shr.r/m32.imm8) 0 k0 0 16))
        (32 (rec-emit-m (rec-form mov.r32.r/m32) k0 (rec-reg :membase) k1 1 0 0 0)
            (rec-x86 (rec-form bswap.r32) 0 k0 0 0))
        (t (rec-emit-m (rec-form mov.r64.r/m64) k0 (rec-reg :membase) k1 1 0 0 0)
           (rec-x86 (rec-form bswap.r64) 0 k0 0 0)))
      ;; the value's plans
      (setf (aref *rec-loaded* 0) k0)
      (setq *rec-reserved* 0)
      (rec-reserve k0)
      (rec-load-value insn t)
      (setq *rec-reserved* 0)
      (let ((dirty *rec-dirty*))
        (declare (type u64 dirty))
        (rec-x86 (rec-form jmp.rel32) 0 0 0 0)
        (setq pj (- *rec-pos* 4))
        ;; the interpreter's way; after it the aliases are what the state
        ;; holds, so the native way's dirty ones stay right
        (rec-patch32 p0)
        (when (> n 8) (rec-patch32 p1))
        (rec-patch32 p2)
        (rec-emit-fallback at i insn)
        (setq *rec-dirty* dirty))
      (rec-patch32 pj)))
  t)

(defun rec-branch-link-out (insn npc)
  "the branch's link, a static value, to its register"
  (declare (type u32 insn npc))
  (let ((g (rec-branch-link-reg insn)))
    (when (and (/= g 255) (/= g 0))
      (let ((v (rec-branch-link insn npc)))
        (rec-begin-insn)
        (let ((r (rec-temp)))
          (rec-x86 (rec-form mov.r64.imm64) 0 r 0 v)
          (rec-gpr-out g r)))))
  nil)
