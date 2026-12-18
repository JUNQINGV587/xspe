;;;; context.lisp - a thread's CONTEXT: the CPU's registers written to and read from the guest's structure.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The x64 CONTEXT ([WINESRC] include/winnt.h, struct _CONTEXT for __x86_64__, facts; [MSDOCS-CONTEXT]):
;;;; P1Home-P6Home 00h-28h, ContextFlags 30h, MxCsr 34h, SegCs 38h, SegDs 3Ah, SegEs 3Ch, SegFs 3Eh,
;;;; SegGs 40h, SegSs 42h, EFlags 44h, Dr0-Dr3 48h-60h, Dr6 68h, Dr7 70h, then Rax 78h ... R15 F0h in the
;;;; CPU's own order (Rax Rcx Rdx Rbx Rsp Rbp Rsi Rdi R8-R15, 8 bytes each), Rip F8h, FltSave 100h (the
;;;; 512-byte FXSAVE image, XMM_SAVE_AREA32), 4D0h bytes in all, 16-byte aligned.
;;;;
;;;; ContextFlags: CONTEXT_AMD64 100000h with CONTROL 1 (SegSs, Rsp, SegCs, Rip, EFlags), INTEGER 2 (the
;;;; other general registers), SEGMENTS 4, FLOATING_POINT 8 (FltSave, MxCsr), DEBUG_REGISTERS 10h.
;;;; The segment selectors are Windows x64's user ones: CS 33h, DS, ES, GS and SS 2Bh, FS 53h ([WINESRC]
;;;; dlls/ntdll/unwind.h, context_arm_to_x64, the x64 CONTEXT Windows gives an ARM64EC thread). The CPU's
;;;; segment registers read them (MOV r/m16, Sreg, 8C /r: RtlCaptureContext stores CS so); a load of a
;;;; segment register changes nothing (64-bit mode's segments are flat, [SDM] Vol. 3A, 3.4.4).

(in-package :os.win32)

;; the selector of segment register N (ES CS SS DS FS GS: 0..5)
(defun win-sel (n)
  (declare (type u8 n))
  (case n (1 #x33) (4 #x53) (t #x2B)))

;; the x86 description's segment registers (src/isa/x86/state.lisp), as the Windows layer defines them
(defun isa.x86::x86-sreg (cpu n)
  (declare (type isa.x86::x86 cpu) (type u8 n) (ignorable cpu))
  (win-sel n))
(defun isa.x86::x86-set-sreg (cpu n v)
  (declare (type isa.x86::x86 cpu) (type u8 n) (ignorable cpu n v))
  nil)

(defconstant +context-size+ #x4D0)
(defconstant +context-control+ 1)
(defconstant +context-integer+ 2)
(defconstant +context-segments+ 4)
(defconstant +context-float+ 8)
(defconstant +context-full+ #x10000B)
(defconstant +context-all+ #x10001F)

(defun context-save (ctx flags)
  "the CPU's registers that FLAGS names written in the CONTEXT at CTX (its ContextFlags FLAGS)"
  (declare (type u64 ctx) (type u32 flags))
  (let ((c *cpu*))
    (mem-write 32 (+ ctx #x30) flags :le)
    (when (/= (logand flags +context-control+) 0)
      (mem-write 16 (+ ctx #x38) (win-sel 1) :le)
      (mem-write 16 (+ ctx #x42) (win-sel 2) :le)
      (mem-write 32 (+ ctx #x44) (wrap 32 (isa.x86:x86-rflags c)) :le)
      (mem-write 64 (+ ctx #x98) (gpr 4) :le)
      (mem-write 64 (+ ctx #xF8) (isa.x86:x86-rip c) :le))
    (when (/= (logand flags +context-integer+) 0)
      (dotimes (i 16)
        (unless (= i 4) (mem-write 64 (+ ctx #x78 (* 8 i)) (gpr i) :le))))
    (when (/= (logand flags +context-segments+) 0)
      (mem-write 16 (+ ctx #x3A) (win-sel 3) :le)
      (mem-write 16 (+ ctx #x3C) (win-sel 0) :le)
      (mem-write 16 (+ ctx #x3E) (win-sel 4) :le)
      (mem-write 16 (+ ctx #x40) (win-sel 5) :le))
    (when (/= (logand flags +context-float+) 0)
      (isa.x86::x87-fxsave c (+ ctx #x100))
      (mem-write 32 (+ ctx #x34) (wrap 32 (isa.x86:x86-mxcsr c)) :le)))
  nil)

(defun context-load (ctx)
  "the CPU's registers read from the CONTEXT at CTX, those its ContextFlags name; RIP set by it"
  (declare (type u64 ctx))
  (let ((c *cpu*) (flags (mem-read 32 (+ ctx #x30) :le)))
    (when (/= (logand flags +context-integer+) 0)
      (dotimes (i 16)
        (unless (= i 4) (setf (gpr i) (mem-read 64 (+ ctx #x78 (* 8 i)) :le)))))
    (when (/= (logand flags +context-float+) 0)
      (isa.x86::x87-fxrstor c (+ ctx #x100))
      (setf (isa.x86:x86-mxcsr c) (mem-read 32 (+ ctx #x34) :le)))
    (when (/= (logand flags +context-control+) 0)
      (setf (isa.x86:x86-rflags c) (logior 2 (logand (mem-read 32 (+ ctx #x44) :le) #x00000DD5)))
      (setf (gpr 4) (mem-read 64 (+ ctx #x98) :le))
      (setf (isa.x86:x86-rip c) (mem-read 64 (+ ctx #xF8) :le))
      (setq *cpu-rip-set* 1)))
  nil)
