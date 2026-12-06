;;;; apu.lisp - the 2A03's APU: the frame counter and its IRQ, the status register (the channels: milestone 3).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "APU", "APU Frame Counter". The frame counter counts CPU cycles
;;;; from its last reset. In 4-step mode ($4017 bit 7 clear) its quarter frames
;;;; fall at cycles 7457, 14913, 22371 and 29829 (half frames at 14913 and 29829),
;;;; and it sets the frame interrupt flag at 29828 and 29829 and, with IRQs not
;;;; inhibited, 29830, the last its cycle 0 again (inhibited, 29830 clears it); in
;;;; 5-step mode at 7457, 14913, 22371 and 37281, no flag, 37282 its cycle 0. A
;;;; $4017 write resets it 4 CPU cycles after the write when the write falls on a
;;;; get cycle, 3 on a put cycle (the reset's cycle is the count's 0); in 5-step mode the reset also makes a quarter
;;;; and a half frame. Bit 6 set clears the flag at once. The flag is an IRQ
;;;; source while not inhibited; reading $4015 gives it in bit 6 and clears it at
;;;; the next get cycle's start, after which the counter may set it again in that
;;;; cycle. AccuracyCoin's "Frame Counter IRQ" gives these cycles [ACCURACYCOIN]
;;;; (its errors 6-7, A-D, E-H, I-M). The APU's get and put cycles alternate; a
;;;; get cycle is an even CPU cycle here (*CYCLES*), a choice of the alignment.
;;;; Each CPU cycle runs APU-CYCLE (mem.lisp).
;;;;
;;;; Not described yet (milestone 3): the channels, their length counters
;;;; ($4015's bits 0-4 read 0), the DMC and its DMA; the quarter and half frames
;;;; clock nothing yet.

(in-package :sys.nes)

(declaim (type u32 *fc-cycle*) (type u8 *fc-mode* *fc-inhibit* *fc-flag* *fc-reset-in* *fc-written* *fc-clear*))
(defparameter *fc-cycle* 0)             ; CPU cycles since the frame counter's reset
(defparameter *fc-mode* 0)              ; 1: 5-step
(defparameter *fc-inhibit* 0)           ; $4017 bit 6
(defparameter *fc-flag* 0)              ; the frame interrupt flag
(defparameter *fc-reset-in* 0)          ; CPU cycles to a written reset (0: none pending)
(defparameter *fc-written* 0)           ; the last value written to $4017
(defparameter *fc-clear* 0)             ; 1: a $4015 read's clear waits for the next get cycle

(defun get-cycle-p ()
  "the APU's get cycle: an even CPU cycle"
  (= (logand *cycles* 1) 0))

(defun quarter-frame () nil)
(defun half-frame () nil)

(defun fc-flag-set (on)
  "the frame interrupt flag ON or off, and the IRQ it asserts while not inhibited"
  (declare (type u8 on))
  (setq *fc-flag* on)
  (irq-set +irq-frame+ (if (and (= on 1) (= *fc-inhibit* 0)) 1 0))
  nil)

(defun apu-cycle ()
  "one CPU cycle of the APU: a pending frame counter reset, then the counter's step"
  (if (and (> *fc-reset-in* 0) (= (setq *fc-reset-in* (- *fc-reset-in* 1)) 0))
      (progn
        (setq *fc-cycle* 0)
        (when (= *fc-mode* 1) (quarter-frame) (half-frame)))
      (setq *fc-cycle* (+ *fc-cycle* 1)))
  (when (and (= *fc-clear* 1) (get-cycle-p))
    (setq *fc-clear* 0)
    (fc-flag-set 0))
  (let ((c *fc-cycle*))
    (declare (type u32 c))
    (if (= *fc-mode* 0)
        (case c
          (7457 (quarter-frame))
          (14913 (quarter-frame) (half-frame))
          (22371 (quarter-frame))
          (29828 (fc-flag-set 1))
          (29829 (quarter-frame) (half-frame) (fc-flag-set 1))
          (29830 (fc-flag-set (if (= *fc-inhibit* 0) 1 0)) (setq *fc-cycle* 0))
          (t nil))
        (case c
          (7457 (quarter-frame))
          (14913 (quarter-frame) (half-frame))
          (22371 (quarter-frame))
          (37281 (quarter-frame) (half-frame))
          (37282 (setq *fc-cycle* 0))
          (t nil))))
  nil)

(defun apu-status ()
  "$4015 read: the frame flag in bit 6, cleared at the next get cycle; the channels' bits 0-4 and the DMC's 7
   are 0 yet"
  (setq *fc-clear* 1)
  (ash *fc-flag* 6))

(defun apu-write (a v)
  "a write to $4000-$4013, $4015 or $4017"
  (declare (type u16 a) (type u8 v))
  (when (= a #x4017)
    (setq *fc-written* v *fc-mode* (bit-at v 7) *fc-inhibit* (bit-at v 6)
          *fc-reset-in* (if (get-cycle-p) 4 3))
    (when (= *fc-inhibit* 1) (fc-flag-set 0)))
  nil)

(defun apu-power-on (reset)
  "the APU at power on (RESET 0: as if $4017 were written 0) or reset ($4017's last value written again)"
  (declare (type u8 reset))
  (when (= reset 0) (setq *fc-written* 0 *fc-flag* 0))
  (setq *fc-cycle* 0 *fc-reset-in* 0 *fc-clear* 0)
  (apu-write #x4017 *fc-written*)
  nil)
