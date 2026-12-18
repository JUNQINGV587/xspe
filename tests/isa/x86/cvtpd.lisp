;;;; cvtpd.lisp - CVTPD2DQ (F2 0F E6 /r), lowered and run.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The SDM's CVTPD2DQ page heads its opcode table 'Opcode   Op /   64/32 bit ...' over 'Instruction   En
;;;; Mode ...', a stacked table that sdmgen read as plain rows and dropped (tools/sdmgen/pages.c, L-108); Unity's
;;;; player stopped at an undecoded F2 0F E6. Two doubles become two signed doublewords, rounded as MXCSR.RC says
;;;; (round to nearest even at reset), and the upper 64 bits of the destination are zeroed; a NaN or a value out
;;;; of range is the integer indefinite 80000000h ([SDM] Vol. 2A, CVTPD2DQ, "Operation"; 4.8.3.2).

(in-package :isa.x86)

(defvar *t-cpu* (make-x86))
(declaim (type x86 *t-cpu*))

(defun t-cvt (what lo hi)
  "xmm3 the doubles LO (low) and HI, xmm4 all ones; CVTPD2DQ xmm4, xmm3: WHAT, then xmm4 in hex"
  (declare (type u64 lo hi))
  (setf (aref (x86-xmm *t-cpu*) 3) (logior (ash hi 64) lo)
        (aref (x86-xmm *t-cpu*) 4) #xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF)
  (x86/cvtpd2dq.xmm.xmm/m128 *t-cpu* 4 3)
  (let ((v (aref (x86-xmm *t-cpu*) 4)))
    (host-write-string what) (host-write-string " ")
    (host-write-hex (ldb (byte 64 64) v) 16) (host-write-hex (ldb (byte 64 0) v) 16) (host-newline)))

(define-entry main "main" ()
  ;; 2.5 and -1.5: to nearest even, 2 and -2
  (t-cvt "2.5,-1.5" #x4004000000000000 #xBFF8000000000000)
  ;; a quiet NaN and 3e9 (above 2^31 - 1): the indefinite twice
  (t-cvt "nan,3e9" #x7FF8000000000000 #x41E65A0BC0000000)
  nil)
#-ctil (main)
