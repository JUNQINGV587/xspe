;;;; bios.lisp - the HLE ARM9 BIOS: its interrupt entry and its software interrupts (SWI), done by the machine, no BIOS image read.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A port of [SCARLETNX-NDS] src/nds/bios/bios.c and the BIOS's part of
;;;; src/nds/cpu/cpu.c; the calls' numbers, arguments and results are
;;;; GBATEK's "BIOS Functions" *(unverified)*. The machine (cpu.lisp) takes
;;;; the exception as the CPU does, to the vectors at FFFF0000h, and gives
;;;; every pc in the BIOS's range to BIOS-CALL (sched.lisp's hook, defined
;;;; again here):
;;;;
;;;; - FFFF0018h, the IRQ vector (IRQ mode, its LR the interrupted
;;;;   instruction + 4): R0-R3, R12 and LR pushed on the IRQ stack, R0 the
;;;;   DTCM's end, LR FFFF0290h, then the handler the game left at the DTCM's
;;;;   last word (ARM or Thumb by its bit 0). With none there yet, the
;;;;   interrupt returns at once and 64 bus cycles pass.
;;;; - FFFF0290h, the handler's return: the registers popped, the CPSR from
;;;;   the SPSR, the pc LR - 4 (the BIOS's SUBS PC, LR, #4).
;;;; - FFFF0008h, the SWI vector (supervisor mode, its LR after the SWI): the
;;;;   call's number from the instruction (bits 16-23 of an ARM SWI, 0-7 of a
;;;;   Thumb one). A call that ends at once runs on R0-R3 and returns (the
;;;;   CPSR from the SPSR, the pc LR). Halt, IntrWait and VBlankIntrWait wait
;;;;   as the BIOS does: the caller's CPSR, R11, R12 and return on the
;;;;   supervisor's stack, system mode with the caller's I bit, R2 and LR on
;;;;   its stack, LR FFFF0310h, the pc FFFF02F0h (Halt) or FFFF02D0h
;;;;   (IntrWait's loop), the ARM9 halted.
;;;; - FFFF02D0h, IntrWait's loop, reached when the ARM9 woke and no
;;;;   interrupt it may take came, or after a handler: the flags R1 names out
;;;;   of those the handler keeps at the DTCM's end - 8, IME on; any of them
;;;;   ends the wait, else the ARM9 halts again.
;;;; - FFFF02F0h (Halt's wake) and FFFF0310h: the waiting call's return.
;;;;
;;;; LZ77UnCompReadByCallback, RLUnCompReadByCallback and HuffUnCompReadBy-
;;;; Callback read through functions the game gives (R3); every one the SDK
;;;; gives reads memory from R0 on, so memory is read here and the functions
;;;; are not called, as [SCARLETNX-NDS] does (said once). SoftReset and the
;;;; numbers the BIOS does not have are counted and said once each: the call
;;;; returns with the registers as they were.

(in-package :sys.nds)

(defconstant +bios-irq-return+ #xFFFF0290)
(defconstant +bios-intr-wait+ #xFFFF02D0)
(defconstant +bios-halt+ #xFFFF02F0)
(defconstant +bios-swi-return+ #xFFFF0310)

(declaim (type u64 *bios-calls* *bios-unknown* *bios-irqs*) (type u32 *bios-unknown-last*))
(defparameter *bios-calls* 0)
(defparameter *bios-unknown* 0)
(defparameter *bios-unknown-last* 0)
(defparameter *bios-irqs* 0)


(defun dtcm-end () (+ (logand *cp15-dtcm* #xFFFFF000) #x4000))

;;; ---- the interrupt's entry and return -------------------------------------------------------------------

(defun bios-irq-enter ()
  (let ((handler (cr32 (- (dtcm-end) 4))))
    (if (= handler 0)
        (progn (cpu-cpsr-set (cpu-spsr))
               (setf (arm-pc *cpu*) (wrap 32 (- (gr 14) 4)))
               (setq *cycles* (+ *cycles* 64)))
        (let ((sp (wrap 32 (- (gr 13) 24))))
          (setq *bios-irqs* (+ *bios-irqs* 1))
          (dotimes (i 4) (cw32 (+ sp (* 4 i)) (gr i)))
          (cw32 (+ sp 16) (gr 12))
          (cw32 (+ sp 20) (gr 14))
          (setf (gr 13) sp (gr 0) (dtcm-end) (gr 14) +bios-irq-return+)
          (cpu-jump handler))))
  nil)

(defun bios-irq-return ()
  (let ((sp (gr 13)))
    (dotimes (i 4) (setf (gr i) (cr32 (+ sp (* 4 i)))))
    (setf (gr 12) (cr32 (+ sp 16)) (gr 14) (cr32 (+ sp 20)) (gr 13) (wrap 32 (+ sp 24)))
    (let ((back (gr 14)))
      (cpu-cpsr-set (cpu-spsr))
      (setf (arm-pc *cpu*) (logand (wrap 32 (- back 4)) (if (logbitp 5 (arm-cpsr *cpu*)) #xFFFFFFFE #xFFFFFFFC)))))
  nil)

;;; ---- the calls that wait ----------------------------------------------------------------------------------

(defun bios-wait-enter (at)
  "in supervisor mode from the SWI's vector: the waiting call's frames, then the pc AT, the ARM9 halted"
  (declare (type u32 at))
  (let ((caller (cpu-spsr)) (back (gr 14)))
    (let ((sp (wrap 32 (- (gr 13) 16))))
      (cw32 sp caller) (cw32 (+ sp 4) (gr 11)) (cw32 (+ sp 8) (gr 12)) (cw32 (+ sp 12) back)
      (setf (gr 13) sp))
    (cpu-mode-set #x1F)
    (setf (arm-cpsr *cpu*) (logior (logand (arm-cpsr *cpu*) (lognot #xA0)) (logand caller #x80)))
    (let ((sp (wrap 32 (- (gr 13) 8))))
      (cw32 sp (gr 2)) (cw32 (+ sp 4) (gr 14))
      (setf (gr 13) sp (gr 14) +bios-swi-return+)))
  (setf (arm-pc *cpu*) at)
  (setq *halted* 1)
  nil)

(defun bios-wait-return ()
  (let ((sp (gr 13)))
    (setf (gr 2) (cr32 sp) (gr 14) (cr32 (+ sp 4)) (gr 13) (wrap 32 (+ sp 8))))
  (cpu-mode-set #x13)
  (let* ((sp (gr 13)) (caller (cr32 sp)) (back (cr32 (+ sp 12))))
    (setf (gr 11) (cr32 (+ sp 4)) (gr 12) (cr32 (+ sp 8)) (gr 13) (wrap 32 (+ sp 16)) (gr 14) back)
    (cpu-cpsr-set caller)
    (setf (arm-pc *cpu*) back))
  nil)

(defun intr-check ()
  "the flags R1 names, out of those the handler keeps at the DTCM's end - 8; IME on -> the ones found"
  (let* ((at (- (dtcm-end) 8)) (flags (cr32 at)) (found (logand flags (gr 1))))
    (unless (= found 0) (cw32 at (logxor flags found)))
    (setq *ime* 1)
    found))

;;; ---- the calls that end at once -----------------------------------------------------------------------------
;;; Div, Sqrt, CpuSet, CpuFastSet, BitUnPack, the decompressors and the unfilters are src/sys/gbads/bios.lisp's,
;;; the GBA's BIOS's too; GetCRC16 is the DS's own (below)

(defun bios-say-callback ()
  (when (once 41)
    (say 1 "bios: the game decompresses through the BIOS with its own reader: taken as one that reads memory"))
  nil)

(defun bios-swi (number)
  "the call NUMBER, on the registers -> 1 when it waits (its frames made), else 0"
  (declare (type u32 number))
  (setq *bios-calls* (+ *bios-calls* 1))
  (case number
    (#x03 (setq *cycles* (+ *cycles* (* 2 (gr 0)))) 0)
    ((#x04 #x05)
     (when (= number 5) (setf (gr 0) 1 (gr 1) 1))
     (let ((discard (/= (gr 0) 0)))
       (bios-wait-enter +bios-intr-wait+)
       (when discard (intr-check))
       (setq *ime* 1))
     1)
    (#x06 (bios-wait-enter +bios-halt+) 1)
    (#x09 (bios-div (sext 32 (gr 0)) (sext 32 (gr 1))) 0)
    (#x0B (bios-cpu-set (gr 0) (gr 1) (gr 2) 0) 0)
    (#x0C (bios-cpu-set (gr 0) (gr 1) (gr 2) 1) 0)
    (#x0D (setf (gr 0) (bios-sqrt (gr 0))) 0)
    (#x0E (unless (= (ash (gr 1) -24) 4)
            (let ((c (logand (gr 0) #xFFFF)))
              (declare (type u16 c))
              (dotimes (i (gr 2))
                (setq c (logxor c (cr8 (wrap 32 (+ (gr 1) i)))))
                (dotimes (b 8) (setq c (if (logbitp 0 c) (logxor (ash c -1) #xA001) (ash c -1)))))
              (setf (gr 0) c)))
          0)
    (#x0F (setf (gr 0) 0) 0)
    (#x10 (bios-bit-unpack (gr 0) (gr 1) (gr 2)) 0)
    (#x11 (bios-lz77 (gr 0) (gr 1) 0) 0)
    (#x12 (bios-say-callback) (bios-lz77 (gr 0) (gr 1) 1) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x13 (bios-say-callback) (bios-huffman (gr 0) (gr 1)) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x14 (bios-run-length (gr 0) (gr 1) 0) 0)
    (#x15 (bios-say-callback) (bios-run-length (gr 0) (gr 1) 1) (setf (gr 0) (ash (cr32 (gr 0)) -8)) 0)
    (#x16 (bios-unfilter (gr 0) (gr 1) 1 1) 0)
    (#x18 (bios-unfilter (gr 0) (gr 1) 2 2) 0)
    (#x1F (setq *postflg* (logior (logand (gr 0) 3) (logand *postflg* 1))) 0)
    (t (setq *bios-unknown* (+ *bios-unknown* 1) *bios-unknown-last* number)
       (when (once (+ 42 (logand number 15)))
         (say 0 "bios: SWI " (hex number 2) " is not described (SoftReset, or no such call): it returns at once"))
       0)))

;;; ---- the hooks ------------------------------------------------------------------------------------------------

(defun bios-call (pc)
  (declare (type u32 pc))
  (case pc
    (#xFFFF0018 (bios-irq-enter) t)
    (#xFFFF0290 (bios-irq-return) t)
    (#xFFFF0008
     (let* ((back (gr 14)) (thumb (logbitp 5 (cpu-spsr)))
            (number (if thumb (logand (cr16 (- back 2)) #xFF) (ldb (byte 8 16) (cr32 (- back 4))))))
       (declare (type u32 back number))
       (when (= (bios-swi number) 0)
         (cpu-cpsr-set (cpu-spsr))
         (setf (arm-pc *cpu*) back)))
     t)
    (#xFFFF02D0
     (if (/= (intr-check) 0) (bios-wait-return) (setq *halted* 1))
     t)
    ((#xFFFF02F0 #xFFFF0310) (bios-wait-return) t)
    (t nil)))

(defun bios-reset ()
  (setq *bios-calls* 0 *bios-unknown* 0 *bios-irqs* 0)
  nil)

(defun bios-say-summary ()
  (say 1 "bios: calls " (udec *bios-calls*) ", interrupts entered " (udec *bios-irqs*) ", calls not described "
       (udec *bios-unknown*) " (the last " (hex *bios-unknown-last* 2) ")")
  nil)
