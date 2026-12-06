;;;; flow.lisp - the DSP's jumps, calls, returns, conditional execution, loops, HALT, NOP and NX.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GCDSPUM] 4.8, the conditions of 4.5 (regs.lisp, CONDITION). A call
;;;; pushes the address after itself on the call stack ($st0); RTI pops sr
;;;; from the data stack ($st1) and pc from the call stack. JMPR, JRcc,
;;;; CALLR and CALLRcc take the target from register R, 0-7 (ar0-ix3).
;;;;
;;;; Loops: LOOP, LOOPI, BLOOP and BLOOPI only push the loop's start on the
;;;; call stack, its last instruction on the loop address stack ($st2) and
;;;; its count on the loop counter stack ($st3); the loop hardware does the
;;;; rest after each instruction (exec.lisp, LOOP-END). LOOP and LOOPI loop
;;;; over the next instruction alone. A count of 0 skips the loop: the next
;;;; instruction (LOOP) or the block's last one (BLOOP: execution goes on
;;;; after addrA) ([GCDSPUM] BLOOP, LOOP; [DOLPHINDSP] DSPIntBranch.cpp).

(in-package :isa.gcdsp)

;; the length in words of the opcode at A (exec.lisp's GCDSP-LENGTH)
(defmacro length-at (a) `(gcdsp-length (imem ,a)))

(defgcdsp jmp (branch-to a))
(defgcdsp jcc (when (condition cc) (branch-to a)))
(defgcdsp jmpr (branch-to (rd-reg r)))
(defgcdsp jrcc (when (condition cc) (branch-to (rd-reg r))))

(defgcdsp call (push-stack 0 (gcdsp-npc cpu)) (branch-to a))
(defgcdsp callcc (when (condition cc) (push-stack 0 (gcdsp-npc cpu)) (branch-to a)))
(defgcdsp callr (let ((target (rd-reg r))) (push-stack 0 (gcdsp-npc cpu)) (branch-to target)))
(defgcdsp callrcc
  (when (condition cc) (let ((target (rd-reg r))) (push-stack 0 (gcdsp-npc cpu)) (branch-to target))))

(defgcdsp ret (branch-to (pop-stack 0)))
(defgcdsp retcc (when (condition cc) (branch-to (pop-stack 0))))
(defgcdsp rti (let ((s (pop-stack 1))) (set-reg sr s) (branch-to (pop-stack 0))))
(defgcdsp rticc (when (condition cc) (let ((s (pop-stack 1))) (set-reg sr s) (branch-to (pop-stack 0)))))

;; the next opcode runs only when CC holds
(defgcdsp ifcc
  (unless (condition cc) (branch-to (+ (gcdsp-npc cpu) (length-at (gcdsp-npc cpu))))))

;; a loop over the next opcode, COUNT times
(defmacro loop-next (count)
  (let ((c (gensym "C")))
    `(let ((,c ,count))
       (if (= ,c 0)
           (branch-to (+ (gcdsp-npc cpu) (length-at (gcdsp-npc cpu))))
           (progn (push-stack 0 (gcdsp-npc cpu)) (push-stack 2 (gcdsp-npc cpu)) (push-stack 3 ,c))))))
(defgcdsp loop (loop-next (rd-reg r)))
(defgcdsp loopi (loop-next i))

;; a loop over the opcodes up to A, COUNT times
(defmacro loop-block (count)
  (let ((c (gensym "C")))
    `(let ((,c ,count))
       (if (= ,c 0)
           (branch-to (+ a (length-at a)))
           (progn (push-stack 0 (gcdsp-npc cpu)) (push-stack 2 a) (push-stack 3 ,c))))))
(defgcdsp bloop (loop-block (rd-reg r)))
(defgcdsp bloopi (loop-block i))

;; HALT stops the DSP with pc at itself [GCDSPUM] HALT (DSP_CR_HALT, the machine's control register)
(defgcdsp halt (setf (gcdsp-halt cpu) 1) (branch-to (insn-pc)))

(defgcdsp nop nil)
;; no operation of its own: its extended opcode alone [GCDSPUM] 4.9
(defgcdsp nx nil)
