;;;; cop1.lisp - coprocessor 1's moves, loads, stores and branches: the R5900's and the Allegrex's alike.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The two single-precision FPUs (the R5900's, fpu.lisp; the Allegrex's,
;;;; allegrex.lisp) move words between their 32 registers (mips-fpr), the GPRs
;;;; and memory the same way, and branch on FCR31's condition C (bit 23) the
;;;; same way [EECORE] "COP1 instructions" [MIPSIV]: one description for both.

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

(defmips bc1f (:only :r5900 :allegrex) (:asm "bc1f" (b-rel offset)) (:doc "Branch on FP False")
  (when (= (fcc) 0) (branch-to (branch-target offset))))
(defmips bc1t (:only :r5900 :allegrex) (:asm "bc1t" (b-rel offset)) (:doc "Branch on FP True")
  (when (= (fcc) 1) (branch-to (branch-target offset))))
(defmips bc1fl (:only :r5900 :allegrex) (:asm "bc1fl" (b-rel offset)) (:doc "Branch on FP False Likely")
  (if (= (fcc) 0) (branch-to (branch-target offset)) (nullify)))
(defmips bc1tl (:only :r5900 :allegrex) (:asm "bc1tl" (b-rel offset)) (:doc "Branch on FP True Likely")
  (if (= (fcc) 1) (branch-to (branch-target offset)) (nullify)))
