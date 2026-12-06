;;;; sched.lisp - the GBA's clock: CPU cycles, the board's events, the interrupts, the hooks of the HLE.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Time is counted in the CPU's cycles (16.777216 MHz, params.lisp) in
;;;; *CYCLES*: each access of the bus adds its region's cycles (bus.lisp), so
;;;; an instruction takes the cycles of its fetch and of its loads and stores.
;;;; Each part of the board that acts at a time of its own keeps one event
;;;; slot, the cycle of its next event or none: the LCD (a line's horizontal
;;;; blank, then its end, lcd.lisp), the four timers and the sound's mixer and
;;;; frame sequencer (apu.lisp). *NEXT-EVENT* is the
;;;; earliest; the run loop (cpu.lisp) runs every event due before the next
;;;; instruction. Everything happens in that one order: a run is the same for
;;;; the same cartridge and input.
;;;;
;;;; The interrupt controller (GBATEK "GBA Interrupt Control" *(unverified)*):
;;;; IME (04000208h, bit 0), IE (04000200h) and IF (04000202h, a 1 written
;;;; clears a bit). The bits: 0 VBlank, 1 HBlank, 2 VCount, 3-6 the timers, 7
;;;; the serial port, 8-11 the DMA channels, 12 the keypad, 13 the cartridge.
;;;; The CPU's IRQ line is IME and IE AND IF not zero. Not described: the
;;;; three cycles the line takes to rise after the write or the event that
;;;; lets an interrupt through ([SCARLETNX-AGB] board.c): it rises at once.

(in-package :sys.gba)

;;; ---- the CPU (cpu.lisp runs it; the bus reads its pc for the open bus) ----------------------------

(declaim (type arm *cpu*))
(defparameter *cpu* (make-arm))

(defmacro gr (n) "register N of the CPU" `(aref (arm-r *cpu*) ,n))

;;; ---- the clock and the events --------------------------------------------------------------------

(defconstant +ev-lcd+ 0)
(defconstant +ev-timer0+ 1)              ; to 4: the four timers
(defconstant +ev-sound-mix+ 5)           ; the sound's mixer takes a sample
(defconstant +ev-sound-seq+ 6)           ; the sound's frame sequencer steps
(defconstant +ev-count+ 7)
(defconstant +ev-never+ #xFFFFFFFFFFFFFFFF)

(declaim (type u64 *cycles* *next-event* *insns* *frames*)
         (type (simple-array u64 (7)) *ev-at*)
         (type u8 *gba-stop* *frame-done* *halted*))
(defparameter *cycles* 0)
(defparameter *next-event* +ev-never+)
(defparameter *ev-at* (make-array 7 :element-type 'u64 :initial-element +ev-never+))
(defparameter *insns* 0)                 ; instructions run
(defparameter *frames* 0)                ; frames whole (line 160 began)
(defparameter *gba-stop* 0)              ; 0 the run goes on; 1 a limit; 3 a fault
(defparameter *frame-done* 0)            ; 1 once line 160 began in this run of a frame
(defparameter *halted* 0)                ; 1 while the CPU waits for an interrupt (HALTCNT, the BIOS's Halt)

(defun gba-schedule (slot at)
  "event SLOT due at cycle AT (+EV-NEVER+: none)"
  (declare (type u8 slot) (type u64 at))
  (setf (aref *ev-at* slot) at)
  (let ((m +ev-never+))
    (declare (type u64 m))
    (dotimes (i +ev-count+) (when (< (aref *ev-at* i) m) (setq m (aref *ev-at* i))))
    (setq *next-event* m))
  nil)

;;; ---- the interrupts ------------------------------------------------------------------------------

(defconstant +irq-vblank+ 0)
(defconstant +irq-hblank+ 1)
(defconstant +irq-vcount+ 2)
(defconstant +irq-timer0+ 3)
(defconstant +irq-serial+ 7)
(defconstant +irq-dma0+ 8)
(defconstant +irq-keypad+ 12)
(defconstant +irq-cart+ 13)

(declaim (type u16 *ime* *ie* *if*))
(defparameter *ime* 0)
(defparameter *ie* 0)
(defparameter *if* 0)

(defun gba-irq-raise (bit)
  "interrupt BIT of IF set (a device's request)"
  (declare (type u8 bit))
  (setq *if* (logior *if* (ash 1 bit)))
  nil)

(defun irq-pending-p ()
  "an interrupt the CPU takes when its CPSR's I bit is clear: IME on and IE AND IF not zero"
  (and (= (logand *ime* 1) 1) (/= (logand *ie* *if* #x3FFF) 0)))

;;; ---- the cartridge's image (cart.lisp loads it): its size, the extent the ROM's window holds it over ----

(declaim (type u32 *rom-size* *rom-extent*))
(defparameter *rom-size* 0)
(defparameter *rom-extent* 0)

;;; ---- what the board says one time ----------------------------------------------------------------

(declaim (type (simple-array u8 (64)) *told*))
(defparameter *told* (make-array 64 :element-type 'u8 :initial-element 0))

(defun once (key)
  "T the first time KEY (0-63) is asked: a line the board says one time"
  (declare (type u8 key))
  (if (= (aref *told* key) 0)
      (progn (setf (aref *told* key) 1) t)
      nil))

;;; ---- forward: the registers at 04000000h (io.lisp defines them again), the events (cpu.lisp) -------

(declaim (notinline io-read io-write run-events))
(defun run-events () "every event due by *CYCLES*" nil)
(defun io-read (width a) (declare (type u8 width) (type u32 a) (ignore width a)) 0)
(defun io-write (width a v) (declare (type u8 width) (type u32 a v) (ignore width a v)) nil)

;;; ---- the BIOS's last fetched opcode ---------------------------------------------------------------
;;; The BIOS can be read only by code in the BIOS; a read from anywhere else gives the opcode the BIOS
;;; fetched last, which is one of four when control leaves it ([SCARLETNX-AGB] board.h, from mGBA's
;;; test suite on the console): after the boot, after a software interrupt, in an interrupt's handler
;;; (the BIOS called it), after the handler's return through the BIOS. The HLE BIOS sets it.

(defconstant +bios-op-boot+ #xE129F000)
(defconstant +bios-op-swi+ #xE3A02004)
(defconstant +bios-op-irq+ #xE25EF004)
(defconstant +bios-op-irq-return+ #xE55EC002)

(declaim (type u32 *bios-op*))
(defparameter *bios-op* +bios-op-boot+)

;;; ---- the HLE's hooks: the bios/ area defines them again -------------------------------------------
;;;
;;; Without it (an lle build, which has no BIOS image to run yet) the board says what is missing, one
;;; time, and the run stops where the CPU reaches the BIOS.

(declaim (notinline bios-call bios-reset bios-say-summary))
(defun bios-call (pc)
  "the CPU reached PC in the BIOS (below 4000h): an exception vector, or a return address the HLE BIOS
   left -> T when the BIOS ran it, NIL when nothing did (the run stops)"
  (declare (type u32 pc))
  (when (once 0)
    (say 0 "gba: the CPU reached the BIOS at " (hex pc 8) ", and this build has no BIOS (hle off)"))
  nil)
(defun bios-reset () nil)
(defun bios-say-summary () nil)
