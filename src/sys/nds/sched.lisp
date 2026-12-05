;;;; sched.lisp - the DS's clock: bus cycles, the board's events, the ARM9's interrupts, the hooks of the HLE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Time is counted in bus cycles (33.513982 MHz, params.lisp) in *CYCLES*;
;;;; the ARM9 runs two instructions a bus cycle, as [SCARLETNX-NDS]
;;;; src/nds/cpu/cpu.c charges its blocks (caches and wait states are not
;;;; modelled). Each part of the board that acts at a time of its own keeps
;;;; one event slot, the cycle of its next event or none: the LCD (a line's
;;;; horizontal blank, then its end, lcd.lisp), the four timers' overflows
;;;; (timers.lisp), and the ARM7's two (the sound driver's tick and its
;;;; alarms, which the HLE ARM7 sets, arm7/). *NEXT-EVENT* is the earliest;
;;;; the run loop (cpu.lisp) runs every event due before the next
;;;; instruction. A DMA transfer, a card read and the divider take no time,
;;;; as in [SCARLETNX-NDS]. Everything happens in that one order: a run is the
;;;; same for the same card and input.
;;;;
;;;; The ARM9's interrupt controller (GBATEK "DS Interrupts" *(unverified)*):
;;;; IME (04000208h, bit 0), IE (04000210h) and IF (04000214h, a 1 written
;;;; clears a bit). The bit numbers: 0 VBlank, 1 HBlank, 2 VCount, 3-6 the
;;;; timers, 8-11 the DMA channels, 12 the keypad, 16 IPCSYNC, 17 the IPC send
;;;; FIFO empty, 18 the IPC receive FIFO not empty, 19 the card's transfer done,
;;;; 20 the card's IREQ, 21 the geometry FIFO ([SCARLETNX-NDS] nds.h).

(in-package :sys.nds)

;;; ---- the clock and the events --------------------------------------------------------------------

(defconstant +ev-lcd+ 0)
(defconstant +ev-timer0+ 1)              ; to 4: the four timers
(defconstant +ev-arm7-tick+ 5)           ; the HLE ARM7's sound driver's tick
(defconstant +ev-arm7-alarm+ 6)          ; the first of its alarms due
(defconstant +ev-ipc+ 7)                 ; the ARM7 takes the oldest word the ARM9 sent (io.lisp)
(defconstant +ev-count+ 8)
(defconstant +ev-never+ #xFFFFFFFFFFFFFFFF)

(declaim (type u64 *cycles* *next-event* *insns* *frames*)
         (type (simple-array u64 (8)) *ev-at*)
         (type u8 *nds-stop* *frame-done* *halted*))
(defparameter *cycles* 0)
(defparameter *next-event* +ev-never+)
(defparameter *ev-at* (make-array 8 :element-type 'u64 :initial-element +ev-never+))
(defparameter *insns* 0)                 ; ARM9 instructions run
(defparameter *frames* 0)                ; frames whole (line 192 began)
(defparameter *nds-stop* 0)              ; 0 the run goes on; 1 a limit; 2 the program ended; 3 a fault
(defparameter *frame-done* 0)            ; 1 once line 192 began in this run of a frame
(defparameter *halted* 0)                ; 1 while the ARM9 waits for an interrupt (CP15's wait, the BIOS's Halt)

(defun nds-schedule (slot at)
  "event SLOT due at cycle AT (+EV-NEVER+: none)"
  (declare (type u8 slot) (type u64 at))
  (setf (aref *ev-at* slot) at)
  (let ((m +ev-never+))
    (declare (type u64 m))
    (dotimes (i +ev-count+) (when (< (aref *ev-at* i) m) (setq m (aref *ev-at* i))))
    (setq *next-event* m))
  nil)

;;; ---- the ARM9's interrupts -----------------------------------------------------------------------

(defconstant +irq-vblank+ 0)
(defconstant +irq-hblank+ 1)
(defconstant +irq-vcount+ 2)
(defconstant +irq-timer0+ 3)
(defconstant +irq-dma0+ 8)
(defconstant +irq-keypad+ 12)
(defconstant +irq-ipc-sync+ 16)
(defconstant +irq-ipc-send-empty+ 17)
(defconstant +irq-ipc-recv+ 18)
(defconstant +irq-card-done+ 19)
(defconstant +irq-card-ireq+ 20)
(defconstant +irq-gxfifo+ 21)

(declaim (type u32 *ime* *ie* *if*))
(defparameter *ime* 0)
(defparameter *ie* 0)
(defparameter *if* 0)

(defun nds-irq-raise (bit)
  "interrupt BIT of the ARM9's IF set (the devices' and the GPU's request)"
  (declare (type u8 bit))
  (setq *if* (logior *if* (ash 1 bit)))
  nil)

(defun irq-pending-p ()
  "an interrupt the ARM9 takes when its CPSR's I bit is clear: IME on and IE AND IF not zero"
  (and (= (logand *ime* 1) 1) (/= (logand *ie* *if*) 0)))

;;; ---- what the board says one time --------------------------------------------------------------

(declaim (type (simple-array u8 (64)) *told*))
(defparameter *told* (make-array 64 :element-type 'u8 :initial-element 0))

(defun once (key)
  "T the first time KEY (0-63) is asked: a line the board says one time"
  (declare (type u8 key))
  (if (= (aref *told* key) 0)
      (progn (setf (aref *told* key) 1) t)
      nil))

;;; ---- forward: the registers at 04000000h (io.lisp defines them again) -----------------------------

(declaim (notinline io-read io-write))
(defun io-read (width a) (declare (type u8 width) (type u32 a) (ignore width a)) 0)
(defun io-write (width a v) (declare (type u8 width) (type u32 a v) (ignore width a v)) nil)

;;; ---- the HLE's hooks: the bios/ and arm7/ areas define them again ---------------------------------
;;;
;;; Without them (an lle build, which has no BIOS image and no ARM7 program
;;; run yet) the board says what is missing, one time, and goes on where it
;;; can: the ARM7's side of the FIFO takes the words and answers none.

(declaim (type u64 *arm7-unanswered*))
(defparameter *arm7-unanswered* 0)       ; words sent to the ARM7 that nothing answered
;; main.lisp's options the HLE ARM7 reads: --saves (the save memory in its file), --deterministic (the clock
;; from the guest's time)
(declaim (type u64 *opt-saves*) (type u8 *nds-deterministic*))
(defparameter *opt-saves* 0)
(declaim (type u64 *opt-watch*))
(defparameter *opt-watch* 0)            ; --watch: the ARM9's writes to the word at this address said; 0 none
(defparameter *nds-deterministic* 0)

(declaim (notinline bios-call bios-reset arm7-send arm7-sync arm7-line arm7-tick arm7-alarm arm7-reset
                    arm7-say-summary bios-say-summary gpu-say-summary))
(defun bios-call (pc)
  "the ARM9 reached PC in the BIOS's range (FFFF0000h on): an exception vector, or a return address the
   HLE BIOS left -> T when the BIOS ran it, NIL when nothing did (the run stops)"
  (declare (type u32 pc))
  (when (once 0)
    (say 0 "nds: the ARM9 reached the BIOS at " (hex pc 8) ", and this build has no BIOS (hle off)"))
  nil)
(defun bios-reset () nil)
(defun bios-say-summary () nil)
(defun arm7-send (word)
  "the ARM9 sent WORD over the IPC FIFO to the ARM7"
  (declare (type u32 word) (ignore word))
  (setq *arm7-unanswered* (+ *arm7-unanswered* 1))
  (when (once 1) (say 0 "nds: the ARM9 sends to the ARM7, and this build runs no ARM7 (hle off): no answer"))
  nil)
(defun arm7-sync () "the ARM9 wrote IPCSYNC's output" nil)
(defun arm7-line (line) "line LINE of the display began" (declare (type u32 line) (ignore line)) nil)
(defun arm7-tick () (nds-schedule +ev-arm7-tick+ +ev-never+) nil)
(defun arm7-alarm () (nds-schedule +ev-arm7-alarm+ +ev-never+) nil)
(defun arm7-reset () "the ARM7's side at the boot (its devices, its events)" nil)
(defun arm7-say-summary () nil)
;; the GPU's counts at a run's end (a GPU area may define it again)
(defun gpu-say-summary () nil)
