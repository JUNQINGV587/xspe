;;;; vrgaph.lisp - the VR4300 HLE build's own gap: an access outside 32-bit kernel mode and xkphys is refused.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An HLE build describes only 32-bit kernel mode and xkphys
;;;; (src/isa/mips/mmu4k.lisp). A load in user mode, or with KX at another
;;;; 64-bit address, is refused: +exc-unsupported+
;;;; with mips-why +vr-gap-hle-mode+, named one time (vrdefs.lisp). Each case
;;;; is one instruction through VR4300-EXECUTE. HLE build only (vrhle.lisp).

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

(format t "vr4300 hle gaps: ~D wrong~%" *vr-fails*)
