;;;; clocks.lisp - tests of the EE's clocks in the middle of a run: the timers, COP0's Count, the performance counters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A small EE program, assembled from the R5900's DEFMIPS encodings, run by
;;;; the machine's loop (src/sys/ps2/run.lisp), which runs it in runs of up
;;;; to 2000 instructions. Within one run:
;;;;  - timer 0 at BUSCLK, read twice, one instruction apart: one count on
;;;;    (an instruction is two EE cycles, a BUSCLK count two);
;;;;  - COP0's Count read twice the same way: two on (it counts every cycle);
;;;;  - the performance counters ([PS2AUTOTESTS] cpu/ee_cop0/performance):
;;;;    PCCR with CTE, counter 0 in every mode on event 1 (processor cycle),
;;;;    counter 1 on event 1 in no mode, over a loop: counter 0 counts the
;;;;    loop's cycles, counter 1 nothing;
;;;;  - timer 1 at a 256th of BUSCLK (a count every 512 EE cycles), its MODE
;;;;    written again every 4 instructions, 1000 times: a write drops no part
;;;;    of a tick, so it counts what Count says went by, over 512.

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
;; the results at #x200000: +0 and +4 timer 0's two reads, +8 and +C Count's, +10 and +14 the counters after the
;; loop, +18 timer 1 after the writes, +1C and +20 Count before and after them
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *main*
    (isa.mips:mips-assemble
     :r5900
     '((lui 16 #x20) (lui 9 #x1000)
       ;; timer 0 from 0 at BUSCLK: COUNT 0, MODE CUE
       (sw 0 0 9) (addiu 8 0 #x80) (sw 8 #x10 9)
       (lw 10 0 9) (lw 11 0 9) (sw 10 0 16) (sw 11 4 16)
       (mfc0 12 9) (mfc0 13 9) (sw 12 8 16) (sw 13 12 16)
       ;; PCCR 0 and both counters 0; then CTE, counter 0 EXL K S U on event 1, counter 1 on event 1 in no mode
       (mtps 0 0) (mtpc 0 0) (mtpc 0 1)
       (lui 8 #x8000) (ori 8 8 #x803E) (mtps 8 0)
       (addiu 14 0 100)
       loop1 (addiu 14 14 -1) (bne 14 0 loop1) (sll 0 0 0)
       (mtps 0 0)
       (mfpc 10 0) (mfpc 11 1) (sw 10 #x10 16) (sw 11 #x14 16)
       ;; timer 1 at a 256th of BUSCLK from 0, its MODE written again in a loop of four instructions
       (sw 0 #x800 9) (addiu 8 0 #x82) (sw 8 #x810 9) (mfc0 12 9)
       (addiu 14 0 1000)
       loop2 (sw 8 #x810 9) (addiu 14 14 -1) (bne 14 0 loop2) (sll 0 0 0)
       (lw 10 #x800 9) (mfc0 13 9) (sw 10 #x18 16) (sw 12 #x1C 16) (sw 13 #x20 16)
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
  (check "timer 0 read twice, an instruction apart: one BUSCLK count on"
         (- (ram-read32 #x200004) (ram-read32 #x200000)) 1)
  (check "Count read twice, an instruction apart: two cycles on" (- (ram-read32 #x20000C) (ram-read32 #x200008)) 2)
  ;; from the mtps that starts them to the one that stops them: itself, the loop's count and 100 rounds of three
  (check "counter 0, every mode, processor cycles: the loop's cycles" (ram-read32 #x200010) (* 2 (+ 1 1 300)))
  (check "counter 1, no mode: nothing" (ram-read32 #x200014) 0)
  (let* ((c0 (ram-read32 #x20001C)) (c1 (ram-read32 #x200020)) (ticks (ram-read32 #x200018))
         (want (- (floor c1 512) (floor c0 512))))
    (check "timer 1 at a 256th of BUSCLK, MODE written 1000 times: the ticks Count saw go by, within one"
           (if (<= (abs (- ticks want)) 1) 1 0) 1)
    (check "and that is past the first 10" (if (> ticks 10) 1 0) 1))
  (check "nothing todo or unknown" (+ *kern-todo* *kern-unknown*) 0)
  (say 0 "instructions " (udec *ee-insns*) " cycles " (udec *ee-cycles*))
  nil)

#-ctil (main)
