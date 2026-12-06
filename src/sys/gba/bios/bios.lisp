;;;; bios.lisp - the HLE BIOS: its interrupt entry and its software interrupts (SWI), done by the machine, no BIOS image read.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;;
;;;; A port of [SCARLETNX-AGB] src/agb/cpu/cpu.c's BIOS entries (its interrupt
;;;; stub, the calls that wait, their frames on the stacks and the BIOS's
;;;; addresses); the calls' numbers and arguments are GBATEK's "BIOS
;;;; Functions" *(unverified)*. The machine (cpu.lisp) takes the exception
;;;; as the CPU does, to the vectors at 0, and gives every pc below 4000h to
;;;; BIOS-CALL (sched.lisp's hook, defined again here):
;;;;
;;;; - 18h, the IRQ vector (IRQ mode, its LR the interrupted instruction + 4):
;;;;   R0-R3, R12 and LR pushed on the IRQ stack, R0 04000000h, LR 138h, then
;;;;   the handler the game left at 03007FFCh (read at its mirror 03FFFFFCh),
;;;;   ARM or Thumb by its bit 0. With none there yet the interrupt returns at
;;;;   once. In the handler the BIOS's last fetched opcode is E25EF004h.
;;;; - 138h, the handler's return: the registers popped, the CPSR from the
;;;;   SPSR, the pc LR - 4 (the BIOS's SUBS PC, LR, #4); the last opcode
;;;;   E55EC002h.
;;;; - 08h, the SWI vector (supervisor mode, its LR after the SWI): the call's
;;;;   number from the instruction (bits 16-23 of an ARM SWI, 0-7 of a Thumb
;;;;   one); the last opcode E3A02004h. A call that ends at once runs and
;;;;   returns (the CPSR from the SPSR, the pc LR). Halt, Stop, IntrWait and
;;;;   VBlankIntrWait wait as the BIOS does: the caller's CPSR, R11, R12 and
;;;;   return on the supervisor's stack, system mode in ARM state with the
;;;;   caller's I bit, R2 and LR on its stack, LR 170h; Halt and Stop with R2
;;;;   0 and R12 04000000h at 1B4h; IntrWait with R4 and its return below them,
;;;;   R3 0, R4 1, R12 04000000h at 348h; the CPU halted.
;;;; - 348h, IntrWait's loop: the flags R1 names, out of those the game's
;;;;   handler keeps at 03007FF8h, come out of them into R0 (the rest in R2),
;;;;   IME on; any of them ends the wait (R4 and the return popped, to 170h),
;;;;   else the CPU halts again. VBlankIntrWait is IntrWait with R0 and R1 1;
;;;;   with R0 not 0 the flags asked for are dropped first and the CPU halts.
;;;; - 1B4h (Halt's wake) and 170h: the waiting call's return.
;;;; - 3FF0h: a call that returns at once (SoundDriverGetJumpList's pointers).
;;;;
;;;; The calls that end at once are calls.lisp's; a number the BIOS does not
;;;; have is counted and said once, and returns with the registers as they
;;;; were. Not described: the BIOS's own time for a call ([SCARLETNX-AGB]
;;;; bios_time.c replays it), so a call takes the cycles of its memory
;;;; accesses only.

(in-package :sys.gba)

(defconstant +bios-irq-entry+ #x18)
(defconstant +bios-swi-entry+ #x08)
(defconstant +bios-irq-return+ #x138)
(defconstant +bios-swi-return+ #x170)
(defconstant +bios-halt+ #x1B4)
(defconstant +bios-intr-wait+ #x348)
(defconstant +bios-flags+ #x03007FF8)    ; the interrupts the game's handler flags for IntrWait

(declaim (type u64 *bios-calls* *bios-unknown* *bios-irqs* *bios-sound*) (type u32 *bios-unknown-last*))
(defparameter *bios-calls* 0)
(defparameter *bios-sound* 0)
(defparameter *bios-unknown* 0)
(defparameter *bios-unknown-last* 0)
(defparameter *bios-irqs* 0)

;;; ---- the interrupt's entry and return -------------------------------------------------------------------

(defun bios-irq-enter ()
  (let ((handler (cr32 #x03FFFFFC)))
    (declare (type u32 handler))
    (if (= handler 0)
        (progn (cpu-cpsr-set (cpu-spsr))
               (setf (arm-pc *cpu*) (logand (wrap 32 (- (gr 14) 4))
                                            (if (logbitp 5 (arm-cpsr *cpu*)) #xFFFFFFFE #xFFFFFFFC))))
        (let ((sp (wrap 32 (- (gr 13) 24))))
          (declare (type u32 sp))
          (setq *bios-irqs* (+ *bios-irqs* 1))
          (dotimes (i 4) (cw32 (+ sp (* 4 i)) (gr i)))
          (cw32 (+ sp 16) (gr 12))
          (cw32 (+ sp 20) (gr 14))
          (setf (gr 13) sp (gr 0) #x04000000 (gr 14) +bios-irq-return+)
          (setq *bios-op* +bios-op-irq+)
          (cpu-jump handler))))
  nil)

(defun bios-irq-return ()
  (let ((sp (gr 13)))
    (declare (type u32 sp))
    (dotimes (i 4) (setf (gr i) (cr32 (+ sp (* 4 i)))))
    (setf (gr 12) (cr32 (+ sp 16)) (gr 14) (cr32 (+ sp 20)) (gr 13) (wrap 32 (+ sp 24)))
    (let ((back (gr 14)))
      (declare (type u32 back))
      (cpu-cpsr-set (cpu-spsr))
      (setf (arm-pc *cpu*) (logand (wrap 32 (- back 4)) (if (logbitp 5 (arm-cpsr *cpu*)) #xFFFFFFFE #xFFFFFFFC)))))
  (setq *bios-op* +bios-op-irq-return+)
  nil)

;;; ---- the calls that wait ----------------------------------------------------------------------------------

(defun bios-wait-enter ()
  "in supervisor mode from the SWI's vector: the caller's frame on the supervisor stack, system mode in ARM
   state with the caller's I bit, R2 and LR on its stack, LR the call's return"
  (let ((caller (cpu-spsr)) (back (gr 14)))
    (declare (type u32 caller back))
    (let ((sp (wrap 32 (- (gr 13) 16))))
      (declare (type u32 sp))
      (cw32 sp caller) (cw32 (+ sp 4) (gr 11)) (cw32 (+ sp 8) (gr 12)) (cw32 (+ sp 12) back)
      (setf (gr 13) sp))
    (cpu-mode-set #x1F)
    (setf (arm-cpsr *cpu*) (logior (logand (arm-cpsr *cpu*) (lognot #xA0)) (logand caller #x80)))
    (let ((sp (wrap 32 (- (gr 13) 8))))
      (declare (type u32 sp))
      (cw32 sp (gr 2)) (cw32 (+ sp 4) (gr 14))
      (setf (gr 13) sp (gr 11) (logior (logand caller #x80) #x1F) (gr 14) +bios-swi-return+)))
  nil)

(defun bios-wait-return ()
  "at 170h: R2 and LR back from the system stack, then the caller's frame from the supervisor's"
  (let ((sp (gr 13)))
    (declare (type u32 sp))
    (setf (gr 2) (cr32 sp) (gr 14) (cr32 (+ sp 4)) (gr 13) (wrap 32 (+ sp 8))))
  (cpu-mode-set #x13)
  (let* ((sp (gr 13)) (caller (cr32 sp)) (back (cr32 (+ sp 12))))
    (declare (type u32 sp caller back))
    (setf (gr 11) (cr32 (+ sp 4)) (gr 12) (cr32 (+ sp 8)) (gr 13) (wrap 32 (+ sp 16)) (gr 14) back)
    (arm-set-spsr-of *cpu* caller)
    (cpu-cpsr-set caller)
    (setf (arm-pc *cpu*) (logand back (if (logbitp 5 caller) #xFFFFFFFE #xFFFFFFFC))))
  (setq *bios-op* +bios-op-swi+)
  nil)

(defun intr-check ()
  "the interrupts R1 names that the game's handler flagged: out of the flags into R0, the rest in R2; IME on
   -> the ones found"
  (let* ((flags (cr16 +bios-flags+)) (found (logand flags (gr 1))))
    (declare (type u32 flags found))
    (unless (= found 0) (cw16 +bios-flags+ (logxor flags found)))
    (setf (gr 0) found (gr 2) (logxor flags found))
    (setq *ime* 1)
    found))

(defun intr-wait ()
  "IntrWait's loop at 348h: over once a flag it waits for is set (R4 and its return popped), else halted"
  (setf (gr 14) (+ +bios-intr-wait+ 4))
  (if (= (intr-check) 0)
      (setq *halted* 1)
      (let ((sp (gr 13)))
        (declare (type u32 sp))
        (setf (gr 4) (cr32 sp) (gr 14) (cr32 (+ sp 4)) (gr 13) (wrap 32 (+ sp 8)))
        (setf (arm-pc *cpu*) (logand (gr 14) #xFFFFFFFC))))
  nil)

;;; ---- the calls -------------------------------------------------------------------------------------------------

(defun bios-refused-p (number src)
  "the call NUMBER from the source SRC does nothing: a copy or an unpack from below EWRAM, a decompression from an
   address with none of bits 25-27 (calls.lisp)"
  (declare (type u32 number src))
  (case number
    ((#x0B #x0C #x10) (< src #x02000000))
    ((#x11 #x12 #x13 #x14 #x15 #x16 #x17 #x18) (= (logand src #x0E000000) 0))
    (t nil)))

(defun bios-sound-driver (number)
  "the BIOS's sound driver, not described: the call returns at once, said once"
  (declare (type u32 number))
  (setq *bios-sound* (+ *bios-sound* 1))
  (when (once (+ 48 (logand number 15)))
    (say 1 "bios: SWI " (hex number 2) " is the BIOS's sound driver, not described: it returns at once"))
  nil)

(defun bios-stream-ends ()
  "R0 and R1 where Huffman's or an unfilter's streams ended, as the GBA's BIOS leaves them"
  (setf (gr 0) *bios-src-end* (gr 1) *bios-dst-end*)
  nil)

(defun bios-swi (number)
  "the call NUMBER, on the registers -> 1 when it does not return to its caller (it waits, its frames made, or it
   reset the machine), else 0"
  (declare (type u32 number))
  (setq *bios-calls* (+ *bios-calls* 1))
  (if (bios-refused-p number (gr 0))
      0
      (case number
        (#x00 (bios-soft-reset) 1)
        (#x01 (bios-register-ram-reset (gr 0)) 0)
        ((#x02 #x03)
         (bios-wait-enter)
         (setf (gr 2) 0 (gr 12) #x04000000 (arm-pc *cpu*) +bios-halt+)
         (setq *halted* 1)
         1)
        ((#x04 #x05)
         (when (= number 5) (setf (gr 0) 1 (gr 1) 1))
         (let ((discard (/= (gr 0) 0)))
           (bios-wait-enter)
           (let ((sp (wrap 32 (- (gr 13) 8))))
             (declare (type u32 sp))
             (cw32 sp (gr 4)) (cw32 (+ sp 4) (gr 14))
             (setf (gr 13) sp))
           (setf (gr 3) 0 (gr 4) 1 (gr 12) #x04000000 (arm-pc *cpu*) +bios-intr-wait+)
           (when discard
             (intr-check)
             (setf (gr 14) (- +bios-intr-wait+ 4))
             (setq *halted* 1)))
         1)
        (#x06 (bios-div (sext 32 (gr 0)) (sext 32 (gr 1))) 0)
        (#x07 (bios-div (sext 32 (gr 1)) (sext 32 (gr 0))) 0)
        (#x08 (setf (gr 0) (bios-sqrt (gr 0))) 0)
        (#x09 (setf (gr 0) (wrap 32 (bios-arctan (sext 32 (gr 0)))) (gr 1) (wrap 32 *atan-a*) (gr 3) (wrap 32 *atan-b*))
         0)
        (#x0A (setq *atan-a* (sext 32 (gr 1)))
         (setf (gr 0) (bios-arctan2 (sext 32 (gr 0)) (sext 32 (gr 1))) (gr 1) (wrap 32 *atan-a*) (gr 3) #x170)
         0)
        (#x0B (bios-cpu-set (gr 0) (gr 1) (gr 2) 0) 0)
        (#x0C (bios-cpu-set (gr 0) (gr 1) (gr 2) 1) 0)
        (#x0D (setf (gr 0) #xBAAE187F) 0)
        (#x0E (bios-bg-affine-set (gr 0) (gr 1) (gr 2)) 0)
        (#x0F (bios-obj-affine-set (gr 0) (gr 1) (gr 2) (gr 3)) 0)
        (#x10 (bios-bit-unpack (gr 0) (gr 1) (gr 2)) 0)
        (#x11 (bios-lz77 (gr 0) (gr 1) 0) 0)
        (#x12 (bios-lz77 (gr 0) (gr 1) 1) 0)
        (#x13 (bios-huffman (gr 0) (gr 1)) (bios-stream-ends) 0)
        (#x14 (bios-run-length (gr 0) (gr 1) 0) 0)
        (#x15 (bios-run-length (gr 0) (gr 1) 1) 0)
        (#x16 (bios-unfilter (gr 0) (gr 1) 1 1) (bios-stream-ends) 0)
        (#x17 (bios-unfilter (gr 0) (gr 1) 1 2) (bios-stream-ends) 0)
        (#x18 (bios-unfilter (gr 0) (gr 1) 2 2) (bios-stream-ends) 0)
        ;; SoundBias: the level at once (the BIOS steps it there)
        (#x19 (cw16 #x04000088 (logior (logand (cr16 #x04000088) #xFC00) (if (= (gr 0) 0) 0 #x200))) 0)
        (#x1F (setf (gr 0) (bios-midi-key-2-freq (gr 0) (gr 1) (gr 2))) 0)
        ((#x1A #x1B #x1C #x1D #x1E #x20 #x21 #x22 #x23 #x24 #x28 #x29 #x2F) (bios-sound-driver number) 0)
        ;; MultiBoot: no cable, the transfer fails
        (#x25 (setf (gr 0) 1) 0)
        ;; SoundDriverGetJumpList: 36 pointers to a call that returns at once
        (#x2A (dotimes (i 36) (cw32 (wrap 32 (+ (gr 0) (* 4 i))) +bios-nop+))
         (setf (gr 0) (wrap 32 (+ (gr 0) (* 36 4))) (gr 1) 0)
         0)
        (t (setq *bios-unknown* (+ *bios-unknown* 1) *bios-unknown-last* number)
           (when (once (+ 16 (logand number 31)))
             (say 0 "bios: SWI " (hex number 2) " is not described: it returns at once, the registers as they were"))
           0))))

;;; ---- the hooks ------------------------------------------------------------------------------------------------

(defun bios-call (pc)
  (declare (type u32 pc))
  (case pc
    (#x18 (bios-irq-enter) t)
    (#x138 (bios-irq-return) t)
    (#x08
     (let* ((back (gr 14)) (thumb (logbitp 5 (cpu-spsr)))
            (number (if thumb (logand (cr16 (- back 2)) #xFF) (ldb (byte 8 16) (cr32 (- back 4))))))
       (declare (type u32 back number))
       (setq *bios-op* +bios-op-swi+)
       (when (= (bios-swi number) 0)
         (cpu-cpsr-set (cpu-spsr))
         (setf (arm-pc *cpu*) back)))
     t)
    (#x348 (intr-wait) t)
    (#x3FF0 (cpu-jump (gr 14)) t)
    ((#x1B4 #x170) (bios-wait-return) t)
    (t nil)))

(defun bios-reset ()
  (setq *bios-calls* 0 *bios-unknown* 0 *bios-irqs* 0 *bios-unknown-last* 0 *bios-sound* 0)
  nil)

(defun bios-say-summary ()
  (say 1 "bios: calls " (udec *bios-calls*) ", interrupts entered " (udec *bios-irqs*) ", the sound driver's "
       (udec *bios-sound*) ", calls not described " (udec *bios-unknown*) " (the last " (hex *bios-unknown-last* 2) ")")
  nil)
