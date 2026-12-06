;;;; sched.lisp - the DS's clock: its event slots, the ARM9's interrupt bits, the hooks of its HLE ARM7.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The clock, the events and the interrupt controller are src/sys/gbads/
;;;; board.lisp's; this file names the DS's. Time is counted in bus cycles
;;;; (33.513982 MHz, params.lisp) in *CYCLES*; the ARM9 runs two instructions
;;;; a bus cycle (base.lisp's +INSNS-PER-CYCLE+), as [SCARLETNX-NDS]
;;;; src/nds/cpu/cpu.c charges its blocks (caches and wait states are not
;;;; modelled). The event slots: the LCD (a line's horizontal blank, then its
;;;; end, lcd.lisp), the four timers' overflows (timers.lisp), and the ARM7's
;;;; three (the sound driver's tick and its alarms, which the HLE ARM7 sets,
;;;; arm7/; the IPC word it takes); cpu.lisp's BOARD-EVENT runs them. A DMA
;;;; transfer, a card read and the divider take no time, as in [SCARLETNX-NDS].
;;;;
;;;; The ARM9's interrupt controller (GBATEK "DS Interrupts" *(unverified)*):
;;;; IME (04000208h, bit 0), IE (04000210h) and IF (04000214h, a 1 written
;;;; clears a bit). The bit numbers: 0 VBlank, 1 HBlank, 2 VCount, 3-6 the
;;;; timers, 8-11 the DMA channels, 12 the keypad, 16 IPCSYNC, 17 the IPC send
;;;; FIFO empty, 18 the IPC receive FIFO not empty, 19 the card's transfer done,
;;;; 20 the card's IREQ, 21 the geometry FIFO ([SCARLETNX-NDS] nds.h).

(in-package :sys.nds)

;;; ---- the event slots (base.lisp's +EV-COUNT+ is 8) -----------------------------------------------------

(defconstant +ev-lcd+ 0)
(defconstant +ev-timer0+ 1)              ; to 4: the four timers
(defconstant +ev-arm7-tick+ 5)           ; the HLE ARM7's sound driver's tick
(defconstant +ev-arm7-alarm+ 6)          ; the first of its alarms due
(defconstant +ev-ipc+ 7)                 ; the ARM7 takes the oldest word the ARM9 sent (io.lisp)

;;; ---- the ARM9's interrupts' bits ----------------------------------------------------------------------------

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

;;; ---- the HLE ARM7's hooks: the arm7/ area defines them again ------------------------------------------
;;;
;;; Without them (an lle build, which has no ARM7 program run yet) the board
;;; says what is missing, one time, and goes on where it can: the ARM7's side
;;; of the FIFO takes the words and answers none.

(declaim (type u64 *arm7-unanswered*))
(defparameter *arm7-unanswered* 0)       ; words sent to the ARM7 that nothing answered
(declaim (type u64 *opt-watch*))
(defparameter *opt-watch* 0)            ; --watch: the ARM9's writes to the word at this address said; 0 none

(declaim (notinline arm7-send arm7-sync arm7-line arm7-tick arm7-alarm arm7-reset arm7-say-summary gpu-say-summary))
(defun arm7-send (word)
  "the ARM9 sent WORD over the IPC FIFO to the ARM7"
  (declare (type u32 word) (ignore word))
  (setq *arm7-unanswered* (+ *arm7-unanswered* 1))
  (when (once 1) (say 0 "nds: the ARM9 sends to the ARM7, and this build runs no ARM7 (hle off): no answer"))
  nil)
(defun arm7-sync () "the ARM9 wrote IPCSYNC's output" nil)
(defun arm7-line (line) "line LINE of the display began" (declare (type u32 line) (ignore line)) nil)
(defun arm7-tick () (board-schedule +ev-arm7-tick+ +ev-never+) nil)
(defun arm7-alarm () (board-schedule +ev-arm7-alarm+ +ev-never+) nil)
(defun arm7-reset () "the ARM7's side at the boot (its devices, its events)" nil)
(defun arm7-say-summary () nil)
;; the GPU's counts at a run's end (a GPU area may define it again)
(defun gpu-say-summary () nil)
