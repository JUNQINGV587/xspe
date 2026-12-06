;;;; cop1.lisp - coprocessor 1's moves, loads, stores and branches: the R5900's and the Allegrex's alike.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The two single-precision FPUs (the R5900's, fpu.lisp; the Allegrex's,
;;;; allegrex.lisp) move words between their 32 registers (mips-fpr), the GPRs
;;;; and memory the same way, and branch on FCR31's condition C (bit 23) the
;;;; same way [EECORE] "COP1 instructions" [MIPSIV]: one description for both,
;;;; but for the R5900's BC1F and BC1T in a delay slot (below).

(in-package :isa.mips)

(defmips mfc1 (:only :r5900 :allegrex) (:asm "mfc1" rt fs) (:doc "Move Word from Floating Point")
  (set-reg gpr rt (reg32 (reg fpr fs))))
(defmips mtc1 (:only :r5900 :allegrex) (:asm "mtc1" rt fs) (:doc "Move Word to Floating Point")
  (set-reg fpr fs (wrap 32 (reg gpr rt))))
(defmips lwc1 (:only :r5900 :allegrex) (:asm "lwc1" ft (simm imm) rs) (:doc "Load Word to Floating Point")
  (let ((a (vaddr rs imm)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :load)
        (set-reg fpr ft (mem 32 a)))))
(defmips swc1 (:only :r5900 :allegrex) (:asm "swc1" ft (simm imm) rs) (:doc "Store Word from Floating Point")
  (let ((a (vaddr rs imm)))
    (if (/= (wrap 2 a) 0)
        (raise :address-error :access :store)
        (set-mem 32 a (reg fpr ft)))))

(defmacro fcc () `(reg-field fcr31 c))

(defmips bc1f (:only :allegrex) (:asm "bc1f" (b-rel offset)) (:doc "Branch on FP False")
  (when (= (fcc) 0) (branch-to (branch-target offset))))
(defmips bc1t (:only :allegrex) (:asm "bc1t" (b-rel offset)) (:doc "Branch on FP True")
  (when (= (fcc) 1) (branch-to (branch-target offset))))

;; The R5900's BC1F and BC1T taken in the delay slot of a taken branch replace it: the instruction after them
;; runs next, then their own target. A console ends ps2autotests' ee_fpu/branchdelay, bc1t in the slot of a
;; bc1t three times over, at the fourth target, where the same chain of bc1tl, and of beq (ee/branchdelay),
;; ends at the second: the first target's instruction as the second branch's slot [PS2AUTOTESTS]. The suite
;; has them only in the slot of a bc1t; in the slot of any taken branch is an inference *(unverified)*.
(defmacro r5900-bc1 (taken offset)
  `(when ,taken
     (when (= (mips-bd cpu) 1) (setf (mips-npc cpu) (wrap 32 (pc-rel 0))))
     (branch-to (branch-target ,offset))))
(defmips bc1f (:only :r5900) (:asm "bc1f" (b-rel offset)) (:doc "Branch on FP False")
  (r5900-bc1 (= (fcc) 0) offset))
(defmips bc1t (:only :r5900) (:asm "bc1t" (b-rel offset)) (:doc "Branch on FP True")
  (r5900-bc1 (= (fcc) 1) offset))
(defmips bc1fl (:only :r5900 :allegrex) (:asm "bc1fl" (b-rel offset)) (:doc "Branch on FP False Likely")
  (if (= (fcc) 0) (branch-to (branch-target offset)) (nullify)))
(defmips bc1tl (:only :r5900 :allegrex) (:asm "bc1tl" (b-rel offset)) (:doc "Branch on FP True Likely")
  (if (= (fcc) 1) (branch-to (branch-target offset)) (nullify)))
