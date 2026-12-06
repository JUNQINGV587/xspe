;;;; vu0.lisp - tests of VU0's micro programs the EE starts: TPC as the EE reads it after one ends.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A small EE program, assembled from the R5900's DEFMIPS encodings and run by the machine's loop
;;;; (src/sys/ps2/run.lisp), as ps2autotests' cpu/vu0_macro/transfer does it [PS2AUTOTESTS]: VU0's micro
;;;; memory cleared and the E bit set in the upper word of pair 29 (byte #xEC), then VCALLMS, VNOP, an
;;;; interlocked CFC2 that waits for the program and CFC2 of TPC (vi26). Pair 29 has E, pair 30 runs as its
;;;; slot, and a console reads TPC #x1F: the pair after them, counted in pairs. The same program from pair
;;;; 16, and from CMSAR0 by VCALLMSR, ends at the same pair.

(in-package :sys.ps2)

(declaim (type (unsigned-byte 32) *fails*))
(defparameter *fails* 0)

(defmacro check (label got want)
  `(let ((g ,got) (w ,want))
     (if (= g w)
         (progn (host-write-string ,(format nil "ok ~A" label)) (host-newline))
         (progn (setq *fails* (+ *fails* 1))
                (host-write-string ,(format nil "FAIL ~A: got " label)) (host-write-hex g 8)
                (host-write-string " want ") (host-write-hex w 8) (host-newline)))))

(defmacro put (words org)
  `(progn ,@(loop for w in (symbol-value words) for a from (symbol-value org) by 4
                  collect `(ram-write32 ,a ,w))))

(defconstant +org+ #x100000)
;; the results at #x200000: +0 TPC after VCALLMS 0, +4 after VCALLMS 16, +8 after VCALLMSR with CMSAR0 0
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *main*
    (isa.mips:mips-assemble
     :r5900
     '((lui 16 #x20) (lui 9 #x1100)
       ;; VU0's micro memory: the first 256 bytes cleared, E in pair 29's upper word
       (addiu 10 0 64) (addu 11 9 0)
       clear (sw 0 0 11) (addiu 10 10 -1) (bne 10 0 clear) (addiu 11 11 4)
       (lui 8 #x4000) (sw 8 #xEC 9)
       (vcallms 0) (vnop) (cfc2.i 0 1) (cfc2 12 26) (sw 12 0 16)
       (vcallms 16) (vnop) (cfc2.i 0 1) (cfc2 12 26) (sw 12 4 16)
       (ctc2 0 27) (vcallmsr 27) (vnop) (cfc2.i 0 1) (cfc2 12 26) (sw 12 8 16)
       (addiu 3 0 4) (syscall 0))                         ; Exit
     #x100000)))

(define-entry main "main" ()
  (put *main* +org+)
  (stage-reset)
  (isa.gs:gs-reset *gsm*)
  (setq *kern-log* 0 *fmt-verbose* 0)
  (kern-boot +org+ 0)
  (ps2-run 2000000 0 #xFFFFFFFFFFFFFFFF)
  (check "stopped at the exit" *run-stop* 1)
  (check "TPC after VCALLMS 0, E in pair 29: the pair after its slot, #x1F" (ram-read32 #x200000) #x1F)
  (check "TPC after VCALLMS 16: the same pair" (ram-read32 #x200004) #x1F)
  (check "TPC after VCALLMSR, CMSAR0 0: the same pair" (ram-read32 #x200008) #x1F)
  (check "nothing todo or unknown" (+ *kern-todo* *kern-unknown*) 0)
  nil)

#-ctil (main)
