;;;; sched.lisp - the NES's clocks: the master clock, the CPU's cycles, the PPU's dots, the frames, the interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "Cycle reference chart", "Clock rate": an NTSC console's master
;;;; clock is 236.25 / 11 MHz (21477272.7 Hz); the CPU's cycle is 12 of its
;;;; clocks, the PPU's dot 4. The machine counts the master clock (*MASTER*):
;;;; each CPU cycle moves it 12 (mem.lisp), and the PPU makes a dot each time
;;;; it passes *PPU-NEXT*. A frame is 262 lines of 341 dots, one dot less on an
;;;; odd frame with the picture on (ppu.lisp); it ends, for the run loop and the
;;;; presenter, where the vertical blank starts.
;;;;
;;;; The CPU's IRQ line is the OR of its sources (the APU's frame counter and
;;;; DMC, the mapper's), each a bit of *IRQ-SOURCES*; its NMI is the PPU's
;;;; (ppu.lisp), an edge.

(in-package :sys.nes)

;; where each memory sits in guest memory
(defconstant +ram+ #x00010000)          ; 2 KiB, the CPU's
(defconstant +ciram+ #x00020000)        ; 2 KiB of nametables (4 KiB with a cartridge's own)
(defconstant +pal-ram+ #x00021000)      ; 32 bytes, the palette
(defconstant +oam+ #x00022000)          ; 256 bytes, the sprites
(defconstant +oam2+ #x00022100)         ; 32 bytes, the secondary OAM
(defconstant +prg-ram+ #x00030000)      ; up to 32 KiB, the cartridge's
(defconstant +screen+ #x00080000)       ; 256 x 240 pixels, 16 bits each: the palette entry and the emphasis bits
(defconstant +screen-size+ (+ 256 (* 65536 240)))   ; its width + 65536 x its height
(defconstant +chr+ #x00800000)          ; up to 1 MiB of pattern tables, ROM or RAM
(defconstant +prg-rom+ #x01000000)      ; up to 4 MiB

(defconstant +irq-frame+ 1)             ; the APU's frame counter
(defconstant +irq-dmc+ 2)               ; the APU's DMC
(defconstant +irq-mapper+ 4)            ; the cartridge's

(declaim (type m6502 *cpu*))
(defvar *cpu* (make-m6502))

(declaim (type u64 *master* *ppu-next* *cycles* *insns* *frames* *frame-limit* *insn-limit*)
         (type u8 *nes-stop* *frame-done* *irq-sources*))
(defparameter *master* 0)               ; master clocks since power on
(defparameter *ppu-next* 0)             ; the master clock of the PPU's next dot
(defparameter *cycles* 0)               ; CPU cycles since power on
(defparameter *insns* 0)                ; instructions run (the summary's)
(defparameter *frames* 0)               ; frames ended
(defparameter *frame-limit* 0)          ; 0: none (machine-run sets it)
(defparameter *insn-limit* 0)
(defparameter *nes-stop* 0)             ; 1: a limit ended the run; 2: the program cannot go on
(defparameter *frame-done* 0)           ; 1: a frame ended (ppu.lisp); the run loop clears it
(defparameter *irq-sources* 0)          ; the IRQ sources asserting the line (+IRQ-FRAME+ ...)

(defun irq-set (bit on)
  "source BIT's IRQ asserted (ON 1) or released, and the CPU's IRQ line as their OR"
  (declare (type u8 bit on))
  (setq *irq-sources* (if (= on 1) (logior *irq-sources* bit) (logand *irq-sources* (logxor bit #xFF))))
  (setf (m6502-irq *cpu*) (if (= *irq-sources* 0) 0 1))
  nil)

(defun nes-clock-usec ()
  "the machine's time in microseconds: a master clock is 11/236.25 of one"
  (floor (* *master* 44) 945))
