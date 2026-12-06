;;;; serial.lisp - the Game Boy's serial port: SB, SC, the internal clock, no partner on the cable.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [PANDOCS "Serial Data Transfer (Link Cable)"]. SC = $81 starts a transfer on
;;;; the internal clock, 8192 Hz in normal speed (on the Color, bit 1 makes it 32
;;;; times faster, double speed twice): each clock shifts SB's top bit out and
;;;; the partner's bit in; after eight, SC's bit 7 clears and the serial
;;;; interrupt is requested. On the external clock ($80) the partner drives the
;;;; clock.
;;;;
;;;; No partner is on the cable: every bit in is 1, and an external-clock transfer
;;;; never ends. The internal clock is the system counter's bit 8 (8192 Hz; bit 3
;;;; for the Color's fast clock), the port shifting on its falling edge (a choice:
;;;; the clock's phase against DIV, which mooneye's boot_sclk_align checks).
;;;;
;;;; --serial FILE (the setting GB_SERIAL_OUT): each byte a transfer sends goes to
;;;; FILE as the transfer starts, what test ROMs report through.

(in-package :sys.gb)

(declaim (type u8 *sb* *sc* *serial-bits*))
(defparameter *sb* 0)
(defparameter *sc* 0)
(defparameter *serial-bits* 0)          ; bits shifted in this transfer

;; the byte to the file GB_SERIAL_OUT names, when it does
(defhost host-gb-serial-out ((b u32)) nil nil)

(defun serial-clock-bit () (if (and (= *cgb* 1) (logbitp 1 *sc*)) 3 8))

(defun sc-write (v)
  "a write to SC: a transfer started on the internal clock sends SB"
  (declare (type u8 v))
  (setq *sc* (logand v (if (= *cgb* 1) #x83 #x81)))
  (when (= (logand *sc* #x81) #x81)
    (setq *serial-bits* 0)
    (host-gb-serial-out *sb*))
  nil)

(defun serial-tick (old new)
  "the system counter went from OLD to NEW: on the internal clock's falling edge, a bit shifted"
  (declare (type u16 old new))
  (when (= (logand *sc* #x81) #x81)
    (let ((b (serial-clock-bit)))
      (when (and (logbitp b old) (not (logbitp b new)))
        (setq *sb* (logior (logand (ash *sb* 1) #xFF) 1) *serial-bits* (+ *serial-bits* 1))
        (when (= *serial-bits* 8)
          (setq *sc* (logand *sc* #x7F) *serial-bits* 0)
          (irq-request +irq-serial+)))))
  nil)

(defun sc-read () (logior *sc* (if (= *cgb* 1) #x7C #x7E)))
