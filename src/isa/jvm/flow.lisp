;;;; flow.lisp - the JVM's branches, goto, jsr and ret, tableswitch and lookupswitch.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS21] 6.5. A branch offset is signed and counts from "the address
;;;; of the opcode of this instruction" (6.5.goto): PC-REL with
;;;; :rel-base :pc (state.lisp). The int comparisons are signed
;;;; (6.5.if_icmp<cond>); the reference comparisons compare the references
;;;; (6.5.if_acmp<cond>), and null is 0.
;;;;
;;;; jsr and jsr_w push "the address of the opcode of the instruction
;;;; immediately following" as a returnAddress (6.5.jsr): the kit's is that
;;;; address in guest memory, a 32-bit slot; ret jumps to the returnAddress
;;;; in a local. Every model runs them: a class file of version 51.0 or
;;;; above may not hold them ([JVMS21] 4.9.1), which the loader checks, not
;;;; the instruction.
;;;;
;;;; tableswitch and lookupswitch: after the opcode, 0 to 3 bytes of padding
;;;; up to a multiple of four bytes from the method's code[0] (cb), then
;;;; signed 32-bit words: tableswitch's default, low, high and high - low + 1
;;;; offsets; lookupswitch's default, npairs and the pairs (match, offset)
;;;; sorted by match (6.5.lookupswitch). The words are read from the code
;;;; in memory, as the instruction word holds only the opcode. lookupswitch
;;;; compares the key with each match in order: the specification's
;;;; "binary search" is a choice of speed with the same result.

(in-package :isa.jvm)

(defmacro jump (offset) `(branch-to (pc-rel ,offset)))

;;; int against 0
(defjvm ifeq (v) (when (= v 0) (jump (sext 16 offset))))
(defjvm ifne (v) (when (/= v 0) (jump (sext 16 offset))))
(defjvm iflt (v) (when (< (sext 32 v) 0) (jump (sext 16 offset))))
(defjvm ifge (v) (when (>= (sext 32 v) 0) (jump (sext 16 offset))))
(defjvm ifgt (v) (when (> (sext 32 v) 0) (jump (sext 16 offset))))
(defjvm ifle (v) (when (<= (sext 32 v) 0) (jump (sext 16 offset))))
;;; int against int
(defjvm if_icmpeq (a b) (when (= a b) (jump (sext 16 offset))))
(defjvm if_icmpne (a b) (when (/= a b) (jump (sext 16 offset))))
(defjvm if_icmplt (a b) (when (< (sext 32 a) (sext 32 b)) (jump (sext 16 offset))))
(defjvm if_icmpge (a b) (when (>= (sext 32 a) (sext 32 b)) (jump (sext 16 offset))))
(defjvm if_icmpgt (a b) (when (> (sext 32 a) (sext 32 b)) (jump (sext 16 offset))))
(defjvm if_icmple (a b) (when (<= (sext 32 a) (sext 32 b)) (jump (sext 16 offset))))
;;; references
(defjvm if_acmpeq (a b) (when (= a b) (jump (sext 16 offset))))
(defjvm if_acmpne (a b) (when (/= a b) (jump (sext 16 offset))))
(defjvm ifnull (a) (when (= a 0) (jump (sext 16 offset))))
(defjvm ifnonnull (a) (when (/= a 0) (jump (sext 16 offset))))

;;; unconditional
(defjvm goto () (jump (sext 16 offset)))
(defjvm goto_w () (jump (sext 32 offset)))
(defjvm jsr () (jump (sext 16 offset)) (wrap 32 (+ (insn-pc) 3)))
(defjvm jsr_w () (jump (sext 32 offset)) (wrap 32 (+ (insn-pc) 5)))
(defjvm ret () (:wide) (branch-to (local index)))

;;; switches
(defjvm tableswitch (key)
  (let* ((p (wrap 32 (+ (insn-pc) 1 (switch-pad))))
         (low (sext 32 (mem 32 (+ p 4))))
         (high (sext 32 (mem 32 (+ p 8))))
         (i (sext 32 key)))
    (jump (if (or (< i low) (> i high))
              (sext 32 (mem 32 p))
              (sext 32 (mem 32 (+ p 12 (* 4 (- i low)))))))))

(defjvm lookupswitch (key)
  (let* ((p (wrap 32 (+ (insn-pc) 1 (switch-pad))))
         (n (mem 32 (+ p 4)))
         (target (sext 32 (mem 32 p)))
         (k 0))
    (declare (type (unsigned-byte 32) k))
    (loop
      (when (>= k n) (return))
      (when (= (mem 32 (+ p 8 (* 8 k))) key)
        (setq target (sext 32 (mem 32 (+ p 12 (* 8 k)))))
        (return))
      (setq k (+ k 1)))
    (jump target)))
