;;;; video.lisp - SetGsCrt's mode and the machine's timing: PAL's vertical blank at 50 Hz, NTSC's at 59.94 Hz.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An EE program sets the PAL mode, SetGsCrt(1, 3, 0) ([PCSX2VID]
;;;; R5900OpcodeImpl.cpp: modes 1 and 3 PAL, 0 and 2 NTSC), then sleeps; the
;;;; machine's loop runs one second of the EE's clock (294 912 000 cycles). The
;;;; first vertical blank was due before the call, at NTSC's 4 920 115 cycles,
;;;; and each after it 5 898 240 later (50 Hz): 50 in that second, where NTSC
;;;; gives 59. The line is PAL's 64 us (15625 Hz: 18 874 cycles), the unit of
;;;; the EE timers' HBLNK clock and of SetAlarm. Then the NTSC mode, set as the
;;;; kernel does: from the next vertical blank on, 59.94 Hz again.

(in-package :sys.ps2)

(declaim (type (unsigned-byte 32) *fails*))
(defparameter *fails* 0)

(defmacro check (label got want)
  `(let ((g ,got) (w ,want))
     (if (= g w)
         (progn (host-write-string ,(format nil "ok ~A" label)) (host-newline))
         (progn (setq *fails* (+ *fails* 1))
                (host-write-string ,(format nil "FAIL ~A: got " label)) (host-write-udec g)
                (host-write-string " want ") (host-write-udec w) (host-newline)))))

(defmacro put (words org)
  `(progn ,@(loop for w in (symbol-value words) for a from (symbol-value org) by 4
                  collect `(ram-write32 ,a ,w))))

(defconstant +org+ #x100000)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *main*
    (isa.mips:mips-assemble
     :r5900
     '((addiu 4 0 1) (addiu 5 0 3) (addiu 6 0 0) (addiu 3 0 2) (syscall 0)   ; SetGsCrt(1, 3 PAL, 0)
       (addiu 3 0 #x32) (syscall 0)                                         ; SleepThread
       spin (beq 0 0 spin) (sll 0 0 0))
     #x100000)))

(define-entry main "main" ()
  (put *main* +org+)
  (stage-reset)
  (isa.gs:gs-reset *gsm*)
  (setq *kern-log* 0 *fmt-verbose* 0)
  (kern-boot +org+ 0)
  (ps2-run 0 0 (+ +ee-hz+ 1))
  (check "PAL: vertical blanks in the first second" *vblanks* 50)
  (check "PAL: SetGsCrt's mode kept" *video-mode* 3)
  (check "PAL: cycles of a line (HBLNK, SetAlarm)" *hsync-cycles* 18874)
  (check "PAL: cycles of a vertical blank's period" *vblank-cycles* 5898240)
  (check "PAL: cycles of the blank (24.5 lines)" *vblank-len* 462413)
  (video-mode-set 2)
  (ps2-run 0 0 (+ (* 2 +ee-hz+) 1))
  (check "NTSC after PAL: vertical blanks in the second second" (- *vblanks* 50) 59)
  (check "NTSC: cycles of a line" *hsync-cycles* 18743)
  (check "NTSC: cycles of a vertical blank's period" *vblank-cycles* 4920115)
  (check "nothing todo or unknown" (+ *kern-todo* *kern-unknown*) 0)
  (say 0 (udec *fails*) " wrong")
  nil)

#-ctil (main)
