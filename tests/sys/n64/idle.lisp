;;;; idle.lisp - an idle loop's turns counted at once end where running each one ends (src/sys/n64/loop.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Our own program in RDRAM (physical 1000h, run from kseg1): a branch at 1000h and the nop in its delay slot.
;;;; The machine runs it to an odd instruction limit twice: with *IDLE-SKIP* 1, the turns left of a batch counted
;;;; at once once two turns in a row came back to the branch, and with 0, each instruction run. Both runs must end
;;;; with the same instructions, pc, cycles, Count, instructions retired (which Random follows), time and frames.
;;;;   BEQ R0, R0, -1   a branch to itself: an idle loop, batches ended early with *IDLE-SKIP* 1 only
;;;;   JALR R1, R1      R1 the branch's own address: its first turn comes back to it and links R1 past the slot,
;;;;                    so its second jumps out: never two turns in a row, no batch ended early

(in-package :sys.n64)

(defun idle-run (skip word r1)
  "the branch WORD at A000_1000h, R1 its R1, run to 100001 instructions with *IDLE-SKIP* SKIP -> the machine's
   state after"
  (n64-power-on)
  (n64-reset)
  (mem-write 32 #x1000 word)
  (mem-write 32 #x1004 0)                                ; its delay slot: the nop (SLL R0, R0, 0)
  (mips-reset *cpu* #xA0001000)
  (setf (aref (mips-gpr *cpu*) 1) r1)
  (setq *frame-limit* 0 *insn-limit* 100001 *cpi* 1 *idle-skip* skip *idle-skips* 0 *idle-insns* 0)
  (n64-run)
  (list *insns* (mips-pc *cpu*) (mips-cycles *cpu*) (aref (mips-cop0 *cpu*) 9) (mips-retired *cpu*) *now* *frames*
        (aref (mips-gpr *cpu*) 1) *idle-skips* *idle-insns*))

(defun idle-case (name word r1)
  (let ((on (idle-run 1 word r1)) (off (idle-run 0 word r1)))
    (format t "~A: insns ~D ~D~%" name (first on) (first off))
    (format t "~A: the same pc, cycles, Count, retired, time, frames and R1: ~D~%"
            name (if (equal (subseq on 1 8) (subseq off 1 8)) 1 0))
    (format t "~A: batches ended early ~D ~D; instructions counted without running ~D ~D~%" name
            (if (> (nth 8 on) 0) 1 0) (if (> (nth 8 off) 0) 1 0) (if (> (nth 9 on) 0) 1 0) (if (> (nth 9 off) 0) 1 0))
    (unless (equal (subseq on 1 8) (subseq off 1 8))
      (format t "~A: with ~S, without ~S~%" name on off))))

(idle-case "beq" #x1000FFFF 0)                            ; BEQ R0, R0, -1
(idle-case "jalr" #x00200809 #xFFFFFFFFA0001000)          ; JALR R1, R1
