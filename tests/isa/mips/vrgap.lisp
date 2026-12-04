;;;; vrgap.lisp - VR4300 branches in delay slots, Cause.BD of a branch not taken, and the gaps the kit refuses or counts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each section is its own program in kseg1 (code at physical 1000h,
;;;; 2000h, ...), run through VR4300-STEP and VR4300-TAKE-EXCEPTION as a
;;;; machine runs it, or one instruction through VR4300-EXECUTE.
;;;;   - a branch in another branch's delay slot: its target and its link
;;;;     are formed from the next instruction's address, the first branch's
;;;;     target ([AETHER64] src/cpu/interp.c branch_target, worked by hand);
;;;;   - a branch not taken still makes a delay slot (Cause.BD, EPC the
;;;;     branch); a likely branch not taken makes none ([AETHER64]
;;;;     src/cpu/cpu_internal.h cpu_branch, cpu_branch_likely);
;;;;   - the gaps (src/isa/mips/vrdefs.lisp): each is counted in mips-gaps
;;;;     and named one time in the output; a refused one stays pending as
;;;;     +exc-unsupported+ with mips-why.
;;;; LLE build. tests/isa/mips/vrgaph.lisp has the HLE build's own gap.

(in-package :isa.mips)

(defvar *vr-fails* 0)

(defun vr-want (what got expected)
  (format t "~48A ~X~:[  WRONG, want ~X~;~]~%" what got (eql got expected) expected)
  (unless (eql got expected) (incf *vr-fails*)))

(defun vr-enc (name &rest fields) (apply #'isa-encode 'vr4300 name fields))

(defun vr-program (pa words)
  "put the instruction WORDS at the physical address PA"
  (let ((a pa))
    (dolist (w words) (mem-write 32 a w) (incf a 4))))

(defun vr-steps (cpu n)
  "N steps, each exception taken as the machine takes it"
  (dotimes (i n)
    (vr4300-step cpu)
    (vr4300-take-exception cpu)))

(defun exccode (cpu) (ldb (byte 5 2) (aref (mips-cop0 cpu) 13)))

(defun fresh ()
  "a VR4300 after reset, in kernel mode with ERL and BEV clear"
  (let ((cpu (make-mips)))
    (vr4300-reset cpu)
    (setf (aref (mips-cop0 cpu) 12) #x34000000)
    cpu))

(defmacro r (n) `(aref (mips-gpr cpu) ,n))
(defmacro c0 (n) `(aref (mips-cop0 cpu) ,n))
(defmacro c0w (n) `(aref (mips-cop0w cpu) ,n))

;;; ---- a branch in a delay slot: target and link from the next instruction ----
(let ((cpu (fresh)))
  ;; A0001000 beq -> A0001014; its slot A0001004 beq +8: from A0001014 (the
  ;; next instruction) A0001034, not A0001028 (its own address + 4)
  (vr-program #x1000 (list (vr-enc 'beq :rs 0 :rt 0 :offset 4)
                           (vr-enc 'beq :rs 0 :rt 0 :offset 8)))
  (vr-program #x1014 (list (vr-enc 'addiu :rt 8 :rs 0 :imm 1)))
  (vr-program #x1028 (list (vr-enc 'addiu :rt 10 :rs 0 :imm 3)))
  (vr-program #x1034 (list (vr-enc 'addiu :rt 9 :rs 0 :imm 2)))
  (mips-reset cpu #xA0001000)
  (vr-steps cpu 3)
  (vr-want "branch in a slot: the first target ran" (r 8) 1)
  (vr-want "branch in a slot: pc, its target" (mips-pc cpu) #xA0001034)
  (vr-steps cpu 1)
  (vr-want "branch in a slot: its target ran" (r 9) 2)
  (vr-want "branch in a slot: not its pc + 4 + 32" (r 10) 0))

(let ((cpu (fresh)))
  ;; A0002000 beq -> A0002014; its slot bgezal: the link is A0002014 + 4
  (vr-program #x2000 (list (vr-enc 'beq :rs 0 :rt 0 :offset 4)
                           (vr-enc 'bgezal :rs 0 :offset 8)))
  (mips-reset cpu #xA0002000)
  (vr-steps cpu 2)
  (vr-want "bgezal in a slot: link, the next + 4" (r 31) #xFFFFFFFFA0002018)
  (vr-want "bgezal in a slot: target" (mips-nnpc cpu) #xA0002034))

;;; ---- Cause.BD: a branch not taken ---------------------------------------
(let ((cpu (fresh)))
  (vr-program #x3000 (list (vr-enc 'bne :rs 0 :rt 0 :offset 3) (vr-enc 'syscall)))
  (mips-reset cpu #xA0003000)
  (vr-steps cpu 2)
  (vr-want "syscall in a not-taken slot: EPC the branch" (c0w 14) #xFFFFFFFFA0003000)
  (vr-want "syscall in a not-taken slot: BD" (ldb (byte 1 31) (c0 13)) 1))

(let ((cpu (fresh)))
  (vr-program #x3100 (list (vr-enc 'bnel :rs 0 :rt 0 :offset 3)
                           (vr-enc 'addiu :rt 8 :rs 0 :imm 1)
                           (vr-enc 'syscall)))
  (mips-reset cpu #xA0003100)
  (vr-steps cpu 2)
  (vr-want "bnel not taken: slot skipped" (r 8) 0)
  (vr-want "bnel not taken: EPC the syscall" (c0w 14) #xFFFFFFFFA0003108)
  (vr-want "bnel not taken: no BD" (ldb (byte 1 31) (c0 13)) 0))

;;; ---- counted: DIV with bits 63 and 31 of the divisor different -----------
(let ((cpu (fresh)))
  (setf (r 1) 7 (r 2) #x80000000)
  (dotimes (i 2)
    (mips-reset cpu #xA0004000)
    (vr4300-execute cpu (vr-enc 'div :rs 1 :rt 2)))
  (vr-want "div 7 / 0_80000000h: counted twice" (aref (mips-gaps cpu) +vr-gap-div-sign+) 2)
  (vr-want "div 7 / 0_80000000h: lo (aether64's)" (mips-lo cpu) 0)
  (vr-want "div 7 / 0_80000000h: hi (aether64's)" (mips-hi cpu) 7)
  (vr-want "div: no exception" (mips-exc cpu) 0)
  (setf (r 2) #xFFFFFFFF80000000)
  (vr4300-execute cpu (vr-enc 'div :rs 1 :rt 2))
  (vr-want "div by a sign-extended word: not counted" (aref (mips-gaps cpu) +vr-gap-div-sign+) 2))

;;; ---- refused: a pc that is not a sign-extended 32-bit address -------------
(let ((cpu (fresh)))
  ;; JR to 1_0000_0000h
  (vr-program #x5000 (list (vr-enc 'jr :rs 1) 0))
  (setf (r 1) #x100000000)
  (mips-reset cpu #xA0005000)
  (vr-steps cpu 1)
  (vr-want "jr 1_00000000h: refused" (mips-exc cpu) +exc-unsupported+)
  (vr-want "jr 1_00000000h: why" (mips-why cpu) +vr-gap-pc64+)
  (vr-want "jr 1_00000000h: pc at the jr" (mips-pc cpu) #xA0005000)
  (vr-want "jr 1_00000000h: no vector taken" (logand (c0 12) 2) 0)
  ;; ERET to an EPC of 64 bits
  (setf (mips-exc cpu) 0 (c0 12) (logior (c0 12) 2) (c0w 14) #x123456780)
  (vr-program #x5100 (list (vr-enc 'eret)))
  (mips-reset cpu #xA0005100)
  (vr-steps cpu 1)
  (vr-want "eret to 1_23456780h: refused" (mips-exc cpu) +exc-unsupported+)
  (vr-want "eret to 1_23456780h: EXL kept" (logand (c0 12) 2) 2)
  ;; a branch from 7FFF_FFF0h to 0000_0000_8000_0034h
  (setf (mips-exc cpu) 0 (c0 12) #x34000000)
  (mips-reset cpu #x7FFFFFF0)
  (vr4300-execute cpu (vr-enc 'beq :rs 0 :rt 0 :offset #x10))
  (vr-want "beq to 0_80000034h: refused" (mips-exc cpu) +exc-unsupported+)
  ;; the instruction at 7FFF_FFFCh falls through to 0000_0000_8000_0000h
  (setf (mips-exc cpu) 0)
  (mips-reset cpu #x7FFFFFFC)
  (vr4300-step cpu)
  (vr-want "fall-through from 7FFFFFFCh: refused" (mips-exc cpu) +exc-unsupported+)
  (vr-want "pc64: counted four times, named one time" (aref (mips-gaps cpu) +vr-gap-pc64+) 4))

;;; ---- counted: WatchLo and Status.KSU 3 -----------------------------------
(let ((cpu (fresh)))
  (vr4300-cop0-write cpu 18 0)
  (vr-want "WatchLo 0: not counted" (aref (mips-gaps cpu) +vr-gap-watch+) 0)
  (vr4300-cop0-write cpu 18 #x1001)
  (vr-want "WatchLo with W: counted" (aref (mips-gaps cpu) +vr-gap-watch+) 1)
  (vr4300-cop0-write cpu 12 #x10)
  (vr-want "KSU 2 (user): not counted" (aref (mips-gaps cpu) +vr-gap-ksu3+) 0)
  (vr4300-cop0-write cpu 12 #x18)
  (vr-want "KSU 3: counted" (aref (mips-gaps cpu) +vr-gap-ksu3+) 1)
  (vr-want "KSU 3: user mode" (vr4300-mode (c0 12)) 2))

(format t "vr4300 gaps: ~D wrong~%" *vr-fails*)
