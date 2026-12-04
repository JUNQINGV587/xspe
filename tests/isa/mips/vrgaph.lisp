;;;; vrgaph.lisp - the VR4300 HLE build's own gaps: an access outside 32-bit kernel mode and xkphys, a pc of 64 bits.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An HLE build describes only 32-bit kernel mode and xkphys
;;;; (src/isa/mips/mmu4k.lisp). A load in user mode, or with KX at another
;;;; 64-bit address, is refused: +exc-unsupported+
;;;; with mips-why +vr-gap-hle-mode+, named one time (vrdefs.lisp). Each case
;;;; is one instruction through VR4300-EXECUTE. Its pc is 32 bits: a jump,
;;;; a branch, an ERET or a fall-through to an address that is not
;;;; sign-extended is refused (+vr-gap-pc64+), run through VR4300-STEP.
;;;; HLE build only (vrhle.lisp).

(in-package :isa.mips)

(defvar *vr-fails* 0)

(defun vr-want (what got expected)
  (format t "~44A ~X~:[  WRONG, want ~X~;~]~%" what got (eql got expected) expected)
  (unless (eql got expected) (incf *vr-fails*)))

(defun vr-enc (name &rest fields) (apply #'isa-encode 'vr4300 name fields))

(let ((cpu (make-mips)))
  (vr4300-reset cpu)
  (setf (aref (mips-cop0 cpu) 12) #x34000000)   ; kernel mode
  (mem-write 32 #x2000 #x12345678)
  (setf (aref (mips-gpr cpu) 1) #xFFFFFFFFA0002000)
  ;; kernel mode, kseg1: described
  (mips-reset cpu #x80001000)
  (vr4300-execute cpu (vr-enc 'lw :rt 2 :rs 1 :imm 0))
  (vr-want "kernel lw kseg1: the word" (aref (mips-gpr cpu) 2) #x12345678)
  (vr-want "kernel lw kseg1: no exception" (mips-exc cpu) 0)
  ;; user mode (KSU 2): refused
  (setf (aref (mips-cop0 cpu) 12) #x34000010 (aref (mips-gpr cpu) 2) 0)
  (mips-reset cpu #x80001000)
  (vr4300-execute cpu (vr-enc 'lw :rt 2 :rs 1 :imm 0))
  (vr-want "user lw: refused" (mips-exc cpu) +exc-unsupported+)
  (vr-want "user lw: why" (mips-why cpu) +vr-gap-hle-mode+)
  (vr-want "user lw: nothing loaded" (aref (mips-gpr cpu) 2) 0)
  ;; kernel mode with KX: xkphys (9000_0000_0000_2000h) is described
  (setf (aref (mips-cop0 cpu) 12) #x34000080 (mips-exc cpu) 0
        (aref (mips-gpr cpu) 1) #x9000000000002000)
  (mips-reset cpu #x80001000)
  (vr4300-execute cpu (vr-enc 'lw :rt 2 :rs 1 :imm 0))
  (vr-want "xkphys lw: the word" (aref (mips-gpr cpu) 2) #x12345678)
  ;; xkuseg past 32 bits (1_0000_2000h): refused
  (setf (aref (mips-gpr cpu) 1) #x100002000 (aref (mips-gpr cpu) 2) 0)
  (mips-reset cpu #x80001000)
  (vr4300-execute cpu (vr-enc 'lw :rt 2 :rs 1 :imm 0))
  (vr-want "xkuseg lw: refused" (mips-exc cpu) +exc-unsupported+)
  (vr-want "counted twice, named one time" (aref (mips-gaps cpu) +vr-gap-hle-mode+) 2))

(defmacro r (n) `(aref (mips-gpr cpu) ,n))
(defmacro c0 (n) `(aref (mips-cop0 cpu) ,n))
(defmacro c0w (n) `(aref (mips-cop0w cpu) ,n))
(defun vr-program (pa words)
  (let ((a pa)) (dolist (w words) (mem-write 32 a w) (incf a 4))))
(defun vr-steps (cpu n)
  (dotimes (i n) (vr4300-step cpu) (vr4300-take-exception cpu)))

;;; ---- refused (HLE): a pc that is not a sign-extended 32-bit address ------
(let ((cpu (make-mips)))
  (vr4300-reset cpu)
  (setf (c0 12) #x34000000)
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

(format t "vr4300 hle gaps: ~D wrong~%" *vr-fails*)
