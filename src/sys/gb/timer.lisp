;;;; timer.lisp - the Game Boy's timer: the system counter (DIV), TIMA, TMA and TAC.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PANDOCS "Timer and Divider Registers", "Timer obscure behaviour"]. DIV is
;;;; the visible part of a system counter that counts every dot (*SYS*, 16 bits:
;;;; DIV its upper byte, 16384 Hz); TIMA counts on the falling edge of the
;;;; counter's bit TAC selects, ANDed with TAC's enable: bit 9 (every 256
;;;; M-cycles), 3 (4), 5 (16) or 7 (64). So
;;;;
;;;;   - a write to DIV clears the counter, and a selected bit that was 1 ticks TIMA;
;;;;   - a write to TAC that turns the selected, enabled bit from 1 to 0 ticks TIMA
;;;;     (a new bit at 0, or the timer turned off with the bit at 1: the monochrome
;;;;     consoles'; the Color's varies between consoles and is not described).
;;;;
;;;; TIMA's overflow: TIMA reads 0 for the M-cycle of the overflow (A), and TMA is
;;;; copied with IF's timer bit set one M-cycle later (B). A write to TIMA during
;;;; A cancels both; one during B is lost to TMA's copy; a write to TMA during B is
;;;; copied too. The devices step after the CPU's access in an M-cycle (mem.lisp),
;;;; so A and B are the M-cycles after the ticks that did the overflow and the copy.
;;;;
;;;; The DIV-APU event, the APU's frame sequencer, is the falling edge of DIV's bit
;;;; 4 (5 in double speed) [PANDOCS "Audio Details", "DIV-APU"], a write to DIV
;;;; included. In double speed the counter goes on counting M-cycles, so it counts
;;;; twice as fast as in normal speed, as DIV and the timer's rates do.

(in-package :sys.gb)

(declaim (type u16 *sys*) (type u8 *tima* *tma* *tac* *tima-state*))
(defparameter *sys* 0)
(defparameter *tima* 0)
(defparameter *tma* 0)
(defparameter *tac* 0)
(defparameter *tima-state* 0)           ; 0 counting, 1 cycle A (overflowed, TIMA 0), 2 cycle B (TMA copied)

(defun tac-bit (tac)
  "the counter's bit TAC's clock select picks"
  (declare (type u8 tac))
  (case (logand tac 3) (0 9) (1 3) (2 5) (t 7)))

(defun timer-input (sys tac)
  "the falling-edge detector's input: the selected bit, ANDed with the enable"
  (declare (type u16 sys) (type u8 tac))
  (if (and (logbitp 2 tac) (logbitp (tac-bit tac) sys)) 1 0))

(defun div-apu-bit () (if (= *double* 1) 13 12))

(defun tima-increment ()
  "TIMA's falling edge: one count, or the overflow (cycle A)"
  (if (= *tima* #xFF)
      (setq *tima* 0 *tima-state* 1)
      (setq *tima* (+ *tima* 1)))
  nil)

(defun timer-tick ()
  "one M-cycle: the overflow's copy if this is cycle B, then the counter's 4 dots and its edges"
  (case *tima-state*
    (1 (setq *tima* *tma* *tima-state* 2) (irq-request +irq-timer+))
    (2 (setq *tima-state* 0)))
  (let* ((old *sys*) (new (wrap 16 (+ old 4))))
    (declare (type u16 old new))
    (setq *sys* new)
    (when (and (= (timer-input old *tac*) 1) (= (timer-input new *tac*) 0))
      (tima-increment))
    (let ((b (div-apu-bit)))
      (when (and (logbitp b old) (not (logbitp b new)))
        (apu-div-event))))
  nil)

(defun div-write ()
  "a write to DIV: the counter cleared, with the edges that makes"
  (let ((old *sys*))
    (declare (type u16 old))
    (setq *sys* 0)
    (when (= (timer-input old *tac*) 1)
      (tima-increment))
    (when (logbitp (div-apu-bit) old)
      (apu-div-event)))
  nil)

(defun tac-write (v)
  "a write to TAC: a selected, enabled bit that goes from 1 to 0 ticks TIMA (the monochrome consoles')"
  (declare (type u8 v))
  (let ((was (timer-input *sys* *tac*)))
    (setq *tac* (logand v 7))
    (when (and (= was 1) (= (timer-input *sys* *tac*) 0))
      (tima-increment)))
  nil)

(defun tima-write (v)
  "a write to TIMA: it cancels an overflow in cycle A, and is lost in cycle B"
  (declare (type u8 v))
  (case *tima-state*
    (1 (setq *tima* v *tima-state* 0))
    (2 nil)
    (t (setq *tima* v)))
  nil)

(defun tma-write (v)
  "a write to TMA: in cycle B, TIMA takes it too"
  (declare (type u8 v))
  (setq *tma* v)
  (when (= *tima-state* 2) (setq *tima* v))
  nil)
