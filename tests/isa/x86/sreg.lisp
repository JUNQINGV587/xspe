;;;; sreg.lisp - MOV r/m, Sreg (8C /r) and MOV Sreg, r/m16 (8E /r) without a system level, lowered and run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SDM's MOV page writes the forms "MOV r16/r32/m16, Sreg" and "MOV r64/m16, Sreg" with a footnote
;;;; mark glued to the operands ("Sreg2", "r/m162"), and splits the register and memory widths; sdmgen did
;;;; not read them, and a Windows program's RtlCaptureContext (mov %cs,0x38(%rcx)) stopped there. With no
;;;; operand-size prefix the destination register takes the selector zero extended to 32 bits, and so to
;;;; 64 ([SDM] Vol. 2B, MOV, "Operation" and footnote 2; Vol. 1, 3.4.1.1: a 32-bit write clears bits 63:32).
;;;; The segment registers here are a machine's (as src/os/win32/nt/context.lisp defines them: CS 33h,
;;;; FS 53h, the others 2Bh); a load records the value it was given.

(in-package :isa.x86)

(defvar *t-cpu* (make-x86))
(declaim (type x86 *t-cpu*))
(declaim (type u64 *t-loaded*))
(defvar *t-loaded* 0)

(defun x86-sreg (cpu n)
  (declare (type x86 cpu) (type u8 n) (ignorable cpu))
  (case n (1 #x33) (4 #x53) (t #x2B)))
(defun x86-set-sreg (cpu n v)
  (declare (type x86 cpu) (type u8 n) (ignorable cpu))
  (setq *t-loaded* (logior (ash n 16) (logand v #xFFFF)))
  nil)

(defun t-show (what v)
  (declare (type u64 v))
  (host-write-string what) (host-write-string " ") (host-write-hex v 16) (host-newline))

(define-entry main "main" ()
  ;; mov %cs,%eax: RAX all ones first; the selector zero extended to 64 bits
  (setf (aref (x86-gprs *t-cpu*) 0) #xFFFFFFFFFFFFFFFF)
  (x86/mov.r16/r32/m16.sreg *t-cpu* 0 1) (t-show "mov cs,eax" (aref (x86-gprs *t-cpu*) 0))
  ;; mov %fs,%rcx (REX.W)
  (setf (aref (x86-gprs *t-cpu*) 1) #xFFFFFFFFFFFFFFFF)
  (x86/mov.r64/m16.sreg *t-cpu* 1 4) (t-show "mov fs,rcx" (aref (x86-gprs *t-cpu*) 1))
  ;; mov %dx,%ds: the low 16 bits of RDX to segment register 3
  (setf (aref (x86-gprs *t-cpu*) 2) #x123456789ABC002B)
  (x86/mov.sreg.r/m16 *t-cpu* 3 2) (t-show "mov dx,ds" *t-loaded*)
  nil)
#-ctil (main)
