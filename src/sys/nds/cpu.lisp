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
;;;; CP15 (GBATEK "ARM CP15 System Control Coprocessor" *(unverified)*,
;;;; [SCARLETNX-NDS] cpu.c coproc): the IDs, the control register, the TCMs'
;;;; places (c9,c1,0 the DTCM, c9,c1,1 the ITCM, which bus.lisp reads), the
;;;; protection unit's regions and the caches' registers (kept, nothing
;;;; behind them: the interpreter has no cache), the wait for an interrupt.
;;;; NDS-CP15-READ and NDS-CP15-WRITE are for the CPU model's CP15 hook, which
;;;; the arm946e model does not call yet (its p15 accesses are UNDEFINED).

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

(defun cp15-control-set (v)
  "CP15's control register: its V bit is the vector base"
  (declare (type u32 v))
  (setq *cp15-control* v)
  (setf (arm-vbase *cpu*) (if (logbitp 13 v) +bios-base+ 0))
  nil)

(declaim (type (simple-array u32 (16)) *cp15-region*) (type (simple-array u32 (8)) *cp15-misc*))
(defparameter *cp15-region* (make-array 16 :element-type 'u32 :initial-element 0))  ; c6: 8 data, 8 instruction
(defparameter *cp15-misc* (make-array 8 :element-type 'u32 :initial-element 0))     ; c2 (2), c3 (2), c5 (4)

(defmacro cp15-misc-index (crn op2)
  `(if (= ,crn 5) (+ 4 (logand ,op2 3)) (+ (if (= ,crn 3) 2 0) (logand ,op2 1))))

(defun nds-cp15-read (key)
  "MRC p15 of KEY (opc1 << 12 | CRn << 8 | CRm << 4 | opc2) -> the value"
  (declare (type u32 key))
  (let ((crn (ldb (byte 4 8) key)) (crm (ldb (byte 4 4) key)) (op2 (ldb (byte 3 0) key)))
    (case key
      ((#x000 #x003 #x004 #x005 #x006 #x007) #x41059461)   ; the main ID
      (#x001 #x0F0D2112)                                    ; the cache type
      (#x002 #x00140180)                                    ; the TCMs' sizes
      (#x100 *cp15-control*)
      (#x910 *cp15-dtcm*)
      (#x911 *cp15-itcm*)
      (t (cond ((/= (ldb (byte 4 12) key) 0) 0)
               ((and (= crn 6) (< op2 2)) (aref *cp15-region* (+ (* 8 op2) (logand crm 7))))
               ((or (= crn 2) (= crn 3) (= crn 5)) (aref *cp15-misc* (cp15-misc-index crn op2)))
               (t 0))))))

(defun nds-cp15-write (key v)
  "MCR p15 of KEY: V written"
  (declare (type u32 key v))
  (let ((crn (ldb (byte 4 8) key)) (crm (ldb (byte 4 4) key)) (op2 (ldb (byte 3 0) key)))
    (case key
      (#x100 (cp15-control-set (logior (logand *cp15-control* (lognot #x000FF085)) (logand v #x000FF085))))
      (#x910 (setq *cp15-dtcm* (logand v #xFFFFF03E)))
      (#x911 (setq *cp15-itcm* (logand v #x0000003E)))
      ((#x704 #x782) (setq *halted* 1))                     ; wait for an interrupt
      (t (cond ((/= (ldb (byte 4 12) key) 0) nil)
               ((and (= crn 6) (< op2 2)) (setf (aref *cp15-region* (+ (* 8 op2) (logand crm 7))) v))
               ((or (= crn 2) (= crn 3) (= crn 5)) (setf (aref *cp15-misc* (cp15-misc-index crn op2)) v))
               ;; the caches' registers (c7) and the lockdowns (c9,c0): nothing behind them
               (t nil)))))
  nil)

;; Until the arm946e model's CP15 hook is in the tree (the armold branch's next step), its MRC and MCR to p15
;; are UNDEFINED: the machine takes an A32 one that raised so (unconditional ones only) to NDS-CP15-READ and -WRITE here (the encoding:
;; cond 1110 opc1 L CRn Rt 1111 opc2 1 CRm, [ARMARM5] A4.1.32 and A4.1.42), and goes on after it. This goes
;; when the hook comes (cp15-bridge's callers then never see p15 raise).
(declaim (type u64 *cp15-bridged*))
(defparameter *cp15-bridged* 0)

(defun cp15-bridge (pc)
  "the A32 MRC or MCR to p15 at PC that raised as UNDEFINED -> T when it was one, done"
  (declare (type u32 pc))
  (if (logbitp 5 (arm-cpsr *cpu*))
      nil
      (let ((insn (bus-read 32 pc)))
        (declare (type u32 insn))
        (if (or (/= (logand insn #x0F000F10) #x0E000F10) (/= (ldb (byte 4 28) insn) 14))
            nil
            (let ((key (logior (ash (ldb (byte 3 21) insn) 12) (ash (ldb (byte 4 16) insn) 8)
                               (ash (ldb (byte 4 0) insn) 4) (ldb (byte 3 5) insn)))
                  (rt (ldb (byte 4 12) insn)))
              (declare (type u32 key rt))
              (setq *cp15-bridged* (+ *cp15-bridged* 1))
              (setf (arm-exc *cpu*) 0)
              (if (logbitp 20 insn)
                  (unless (= rt 15) (setf (gr rt) (nds-cp15-read key)))
                  (nds-cp15-write key (if (= rt 15) (wrap 32 (+ pc 8)) (gr rt))))
              (setf (arm-pc *cpu*) (wrap 32 (+ pc 4)))
              t)))))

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
               (t (arm7-alarm)))))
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
                  ((and (= (arm-exc c) +exc-illegal+) (cp15-bridge pc)) nil)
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
       "; unknown registers " (udec *io-unknown*) "; CP15 accesses bridged " (udec *cp15-bridged*))
  nil)
