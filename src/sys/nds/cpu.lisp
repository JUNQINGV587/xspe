;;;; cpu.lisp - the ARM9: its privileged state's interface, CP15's registers, exceptions, and the machine's run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One AArch32 state (*CPU*, src/isa/a32, the model arm946e) runs the game,
;;;; interpreted, every access through bus.lisp. The run loop runs a frame
;;;; (until line 192 begins, sched.lisp *FRAME-DONE*), the board's events at
;;;; their cycles between instructions, two instructions a bus cycle, as
;;;; [SCARLETNX-NDS] src/nds/cpu/cpu.c charges them.
;;;;
;;;; Exceptions (GBATEK "ARM CPU Exceptions" *(unverified)*, the Arm ARM v5's
;;;; exception entry): an IRQ is taken before the next instruction when IME
;;;; is on, IE AND IF is not zero and the CPSR's I bit is clear: the IRQ
;;;; mode's LR is the next instruction's address + 4, its SPSR the CPSR, the
;;;; CPSR IRQ mode in ARM state with I set, the pc the IRQ vector (18h at the
;;;; vector base: FFFF0000h with CP15's control bit 13, as the DS's ARM9 runs).
;;;; An SVC (SWI) enters the supervisor mode the same way at 08h, its LR the
;;;; next instruction. The vectors are in the BIOS, which is no code here:
;;;; the run loop sees a pc at FFFF0000h or above before it fetches and gives
;;;; it to the BIOS (BIOS-CALL, sched.lisp: the HLE BIOS, bios/, defines it).
;;;; CP15's wait for an interrupt (c7,c0,4 and c7,c8,2) and the BIOS's Halt
;;;; stop the ARM9 until IE AND IF is not zero, whatever IME says.
;;;;
;;;; The privileged state (the modes' banked registers, the SPSRs, the
;;;; exception entry, the vector base) is the CPU model's (src/isa/a32/
;;;; mode.lisp); the machine drives its IRQ line from IME, IE and IF.
;;;;
;;;; CP15 is the model's (src/isa/a32/cp15.lisp); its hook ARM-CP15-WRITTEN,
;;;; defined again here, keeps the bus's copies of the control register and the
;;;; TCMs' regions (bus.lisp), the vector base, and halts the ARM9 at a wait for
;;;; an interrupt. The protection unit's regions are kept, not checked.

(in-package :sys.nds)

(declaim (type arm *cpu*))
(defparameter *cpu* (make-arm))

(defmacro gr (n) "register N of the CPU" `(aref (arm-r *cpu*) ,n))

;;; ---- the privileged state ----------------------------------------------------------------------------------
;;; src/isa/a32's (mode.lisp: the banks, the SPSRs, the exception entry, the vector base); these name its
;;; calls on *CPU* for the machine and the HLE BIOS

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

;;; ---- CP15 ------------------------------------------------------------------------------------------------
;;; The arm946e model's (src/isa/a32/cp15.lisp): the bus reads the control register and the TCMs' regions
;;; from the copies here (bus.lisp), which its hook keeps, as each MCR writes them.

(defun cp15-sync ()
  "the bus's copies of CP15's control register and TCM regions, and the vector base, from the CPU's"
  (let ((r (arm-cp15 *cpu*)))
    (setq *cp15-control* (aref r +cp15-control+) *cp15-dtcm* (aref r +cp15-dtcm+) *cp15-itcm* (aref r +cp15-itcm+)))
  (setf (arm-vbase *cpu*) (if (logbitp 13 *cp15-control*) +bios-base+ 0))
  nil)

(defun arm-cp15-written (cpu key value)
  "the CPU model's hook: a CP15 register written, or a wait for interrupt (#x0704, #x0782), which halts the
   ARM9 until IE AND IF is not zero, whatever IME says (the machine's halt, not the model's)"
  (declare (type arm cpu) (type (unsigned-byte 16) key) (type (unsigned-byte 32) value) (ignore value))
  (if (or (= key #x0704) (= key #x0782))
      (setf (arm-halted cpu) 0 *halted* 1)
      (cp15-sync))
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
    (say 0 ": " (hex (if thumb (bus-read 16 pc) (bus-read 32 pc)) 8) " after " (udec *insns*) " instructions")
    (say-regs)
    (say-trail)))

;;; ---- the run loop --------------------------------------------------------------------------------------------

(declaim (type u8 *half*) (type u64 *insn-limit*))
(defparameter *half* 0)                  ; an instruction run in this bus cycle
(defparameter *insn-limit* 0)            ; 0: none

(defun run-events ()
  "every event due by *CYCLES*, in time's order"
  (loop while (<= *next-event* *cycles*)
        do (let ((slot 0) (at +ev-never+))
             (declare (type u8 slot) (type u64 at))
             (dotimes (i +ev-count+)
               (when (< (aref *ev-at* i) at) (setq at (aref *ev-at* i) slot i)))
             (nds-schedule slot +ev-never+)
             (case slot
               (0 (lcd-event))
               ((1 2 3 4) (timer-event (- slot 1) at))
               (5 (arm7-tick))
               (6 (arm7-alarm))
               (t (ipc-event)))))
  nil)


(defun cpu-step ()
  "one instruction at the pc, or the BIOS's code at a pc in its range"
  (let* ((c *cpu*) (pc (arm-pc c)))
    (setf (aref *cpu-trail* (wrap 4 *insns*)) pc)
    (setq *insns* (+ *insns* 1))
    (if (= *half* 1) (setq *half* 0 *cycles* (+ *cycles* 1)) (setq *half* 1))
    (if (>= pc +bios-base+)
        (unless (bios-call pc)
          (say 0 "nds: the ARM9 is in the BIOS at " (hex pc 8) " (lr " (hex (gr 14) 8) "), which runs no code there")
          (say-trail)
          (setq *nds-stop* 3))
        (progn
          (arm-step c)
          (unless (= (arm-exc c) 0)
            (cond ((= (arm-exc c) +exc-syscall+)
                   (setq *swi-count* (+ *swi-count* 1))
                   (arm-take-exception c))
                  (t (say-stop) (setq *nds-stop* 3)))))))
  nil)

(defun nds-run-frame ()
  "run the machine until its frame is whole (line 192 begins), a limit or a stop"
  (setq *frame-done* 0)
  (loop while (and (= *frame-done* 0) (= *nds-stop* 0))
        do (cond ((>= *cycles* *next-event*) (run-events))
                 ((= *halted* 1)
                  (if (/= (logand *ie* *if*) 0) (setq *halted* 0) (setq *cycles* *next-event*)))
                 ((progn (setf (arm-irq-line *cpu*) (if (irq-pending-p) 1 0))
                         (= (arm-take-interrupt *cpu*) 1))
                  (setq *irq-count* (+ *irq-count* 1)))
                 (t (cpu-step)
                    (when (and (/= *insn-limit* 0) (>= *insns* *insn-limit*)) (setq *nds-stop* 1)))))
  nil)

(defun nds-say-summary ()
  (bios-say-summary)
  (arm7-say-summary)
  (gpu-say-summary)
  (say 0 "run: ARM9 instructions " (udec *insns*) ", frames " (udec *frames*) ", bus cycles " (udec *cycles*)
       ", SWIs " (udec *swi-count*) ", IRQs " (udec *irq-count*) ", pc " (hex (arm-pc *cpu*) 8))
  (say 1 "run: IPC words sent " (udec *ipc-sent*) ", answered " (udec *ipc-replied*) ", unanswered "
       (udec *arm7-unanswered*) "; card commands " (udec *card-commands*) "; DMA units " (udec *dma-units*)
       "; unknown registers " (udec *io-unknown*))
  (say 1 "run: IME " (hex *ime* 1) ", IE " (hex *ie* 8) ", IF " (hex *if* 8) ", halted " (udec *halted*)
       ", cpsr " (hex (arm-cpsr *cpu*) 8) ", lr " (hex (gr 14) 8))
  nil)

(defun watch-say (width a v)
  "--watch: a write of the ARM9 to the word watched, with its pc and lr"
  (declare (type u8 width) (type u32 a v))
  (say 0 "watch: " (udec width) " bits " (hex v 8) " at " (hex a 8) ", frame " (udec *frames*) ", pc "
       (hex (arm-pc *cpu*) 8) ", lr " (hex (aref (arm-r *cpu*) 14) 8))
  nil)
