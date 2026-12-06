;;;; cpu.lisp - the CPU: its privileged state's interface, exceptions, and the machine's run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One AArch32 state (*CPU*, sched.lisp; src/isa/a32, the model arm7tdmi)
;;;; runs the game, interpreted, every access through bus.lisp, which counts
;;;; the cycles. The run loop runs a frame (until line 160 begins, sched.lisp
;;;; *FRAME-DONE*), the board's events at their cycles between instructions.
;;;;
;;;; Exceptions (the Arm ARM v5's exception entry, GBATEK "ARM CPU
;;;; Exceptions" *(unverified)*): an IRQ is taken before the next instruction
;;;; when IME is on, IE AND IF is not zero and the CPSR's I bit is clear: the
;;;; IRQ mode's LR the next instruction's address + 4, its SPSR the CPSR, the
;;;; CPSR IRQ mode in ARM state with I set, the pc the IRQ vector (18h; the
;;;; ARM7TDMI's vectors are at 0). An SVC (SWI) enters the supervisor mode the
;;;; same way at 08h, its LR the next instruction. The vectors are in the
;;;; BIOS, which is no code here: the run loop sees a pc below 4000h before it
;;;; fetches and gives it to the BIOS (BIOS-CALL, sched.lisp: the HLE BIOS,
;;;; bios/, defines it). HALTCNT and the BIOS's Halt stop the CPU until IE AND
;;;; IF is not zero, whatever IME says.

(in-package :sys.gba)

;;; ---- the privileged state ----------------------------------------------------------------------------------
;;; src/isa/a32's (mode.lisp: the banks, the SPSRs, the exception entry); these name its calls on *CPU* for the
;;; machine and the HLE BIOS

(defun cpu-mode-set (mode) (declare (type u32 mode)) (arm-switch-mode *cpu* mode) nil)
(defun cpu-cpsr-set (v) (declare (type u32 v)) (arm-write-cpsr *cpu* v) nil)
(defun cpu-spsr () (arm-spsr-of *cpu*))

(defun cpu-jump (addr)
  "the pc to ADDR, Thumb when its bit 0 is set (BX)"
  (declare (type u32 addr))
  (let ((c *cpu*))
    (setf (arm-pc c) (logand addr #xFFFFFFFE)
          (arm-cpsr c) (logior (logand (arm-cpsr c) (lognot #x20)) (if (logbitp 0 addr) #x20 0))))
  nil)

;;; ---- the trail and the stop --------------------------------------------------------------------------------

(declaim (type (simple-array u32 (16)) *cpu-trail*) (type u32 *swi-count* *irq-count*))
(defparameter *cpu-trail* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *swi-count* 0)
(defparameter *irq-count* 0)

(defun say-trail ()
  "the last 16 addresses run, oldest first"
  (host-write-string "cpu: trail")
  (dotimes (i 16)
    (host-write-string " ") (host-write-hex (aref *cpu-trail* (wrap 4 (+ *insns* i))) 8))
  (host-newline))

(defun say-regs ()
  (host-write-string "cpu:")
  (dotimes (i 15) (host-write-string " r") (host-write-udec i) (host-write-string "=") (host-write-hex (gr i) 8))
  (host-write-string " cpsr=") (host-write-hex (arm-cpsr *cpu*) 8)
  (host-newline))

(defun say-stop ()
  "the CPU raised an exception the machine does not take: what, where, the instruction"
  (let* ((c *cpu*) (pc (arm-pc c)) (thumb (logbitp 5 (arm-cpsr c))))
    (host-write-string "cpu: exception ")
    (host-write-string (case (arm-exc c) (1 "undefined instruction") (2 "unpredictable") (3 "svc") (4 "bkpt")
                         (5 "alignment") (t "?")))
    (host-write-string (if thumb " at (thumb) " " at (arm) "))
    (host-write-hex pc 8)
    (say 0 ": " (hex (if thumb (peek 16 pc) (peek 32 pc)) 8) " after " (udec *insns*) " instructions")
    (say-regs)
    (say-trail)))

;;; ---- the run loop --------------------------------------------------------------------------------------------

(declaim (type u64 *insn-limit*))
(defparameter *insn-limit* 0)            ; 0: none

;; the board's events (timers, the DMA, the sound define theirs again when they are described)
(declaim (notinline timer-event))
(defun timer-event (i at) (declare (type u8 i) (type u64 at) (ignore at)) (gba-schedule (+ +ev-timer0+ i) +ev-never+) nil)

(defun run-events ()
  "every event due by *CYCLES*, in time's order"
  (loop while (<= *next-event* *cycles*)
        do (let ((slot 0) (at +ev-never+))
             (declare (type u8 slot) (type u64 at))
             (dotimes (i +ev-count+)
               (when (< (aref *ev-at* i) at) (setq at (aref *ev-at* i) slot i)))
             (gba-schedule slot +ev-never+)
             (case slot
               (0 (lcd-event))
               (t (timer-event (- slot 1) at)))))
  nil)

(defun cpu-step ()
  "one instruction at the pc, or the BIOS's code at a pc in its range"
  (let* ((c *cpu*) (pc (arm-pc c)))
    (setf (aref *cpu-trail* (wrap 4 *insns*)) pc)
    (setq *insns* (+ *insns* 1))
    (if (< pc +bios-size+)
        (progn
          ;; the BIOS's code takes the bus too: its fetch, one cycle
          (setq *cycles* (+ *cycles* 1))
          (unless (bios-call pc)
            (say 0 "gba: the CPU is in the BIOS at " (hex pc 8) " (lr " (hex (gr 14) 8) "), which runs no code there")
            (say-trail)
            (setq *gba-stop* 3)))
        (progn
          (arm-step c)
          (unless (= (arm-exc c) 0)
            (cond ((= (arm-exc c) +exc-syscall+)
                   (setq *swi-count* (+ *swi-count* 1))
                   (arm-take-exception c))
                  (t (say-stop) (setq *gba-stop* 3)))))))
  nil)

(defun gba-run-frame ()
  "run the machine until its frame is whole (line 160 begins), a limit or a stop"
  (setq *frame-done* 0)
  (loop while (and (= *frame-done* 0) (= *gba-stop* 0))
        do (cond ((>= *cycles* *next-event*) (run-events))
                 ((= *halted* 1)
                  (if (/= (logand *ie* *if* #x3FFF) 0) (setq *halted* 0) (setq *cycles* *next-event*)))
                 ((progn (setf (arm-irq-line *cpu*) (if (irq-pending-p) 1 0))
                         (= (arm-take-interrupt *cpu*) 1))
                  (setq *irq-count* (+ *irq-count* 1)))
                 (t (cpu-step)
                    (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*)) (setq *gba-stop* 1)))))
  nil)

(defun gba-say-summary ()
  (bios-say-summary)
  (say 0 "run: instructions " (udec *insns*) ", frames " (udec *frames*) ", cycles " (udec *cycles*)
       ", SWIs " (udec *swi-count*) ", IRQs " (udec *irq-count*) ", pc " (hex (arm-pc *cpu*) 8))
  (say 1 "run: IME " (hex *ime* 1) ", IE " (hex *ie* 4) ", IF " (hex *if* 4) ", halted " (udec *halted*)
       ", cpsr " (hex (arm-cpsr *cpu*) 8) ", lr " (hex (gr 14) 8))
  (when (>= *fmt-verbose* 1) (say-regs))
  nil)
