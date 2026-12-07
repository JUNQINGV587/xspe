;;;; ym.lisp - the Mega Drive's YM2612: its registers kept, its status register and its timers A and B; no sound yet.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GENSOFT] "Sound": the YM2612 is at A04000h-A04003h for the 68000 (with
;;;; the Z80's bus, mem.lisp), 4000h-4003h for the Z80: an address and a data
;;;; port for registers 00h-FFh of part I and of part II. A read of any of
;;;; its ports is the status: bit 7 busy, bit 1 timer B's flag, bit 0 timer
;;;; A's.
;;;;
;;;; Register 24h-25h: timer A's 10 bits (24h its high 8, 25h's bits 1-0 its
;;;; low 2); 26h: timer B's 8 bits; 27h: bit 0 load (run) A, bit 1 load B,
;;;; bit 2 enable A's flag, bit 3 B's, bit 4 reset A's flag, bit 5 B's, bits
;;;; 7-6 channel 3's mode. Timer A overflows every 18 x (1024 - N)
;;;; microseconds, B every 288 x (256 - N) [GENSOFT] "Sound": a sample of the
;;;; chip is 144 of its clocks (the 68000's clock, a seventh of the master
;;;; clock), so A's period is (1024 - N) x 1008 master clocks and B's
;;;; (256 - N) x 16 x 1008 *(unverified: the 144 is read from memory)*. A
;;;; timer loaded (its load bit from 0 to 1) starts from N; at each overflow
;;;; it is loaded again and, its enable bit set, sets its flag. The flags are
;;;; worked out when the status is read or register 27h written, from the
;;;; master clock: nothing is scheduled. The chip's IRQ pin is not connected
;;;; on the console [GENSOFT] *(unverified)*.
;;;;
;;;; Not described yet: the FM channels, the DAC, the busy flag (it reads
;;;; 0: a write is taken at once), the LFO. The SN76489 PSG at C00011h
;;;; (mem.lisp) is not described: its writes are counted and do nothing.

(in-package :sys.md)

(defconstant +ym-sample-clocks+ 1008)   ; master clocks a sample of the YM2612: 144 of its 7

(declaim (type (simple-array (unsigned-byte 8) (512)) *ym-reg*)
         (type u16 *ym-addr*) (type u8 *ym-status* *ym-ctl*) (type u64 *ym-a-next* *ym-b-next* *psg-writes*))
(defparameter *ym-reg* (make-array 512 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *ym-addr* 0)              ; the register the next data write goes to: part II's at 100h + n
(defparameter *ym-status* 0)            ; the timers' flags (bits 1, 0)
(defparameter *ym-ctl* 0)               ; register 27h
(defparameter *ym-a-next* 0)            ; the master clock of a running timer's next overflow
(defparameter *ym-b-next* 0)
(defparameter *psg-writes* 0)           ; writes to the PSG, which is not described

(defun ym-a-period ()
  (* (- 1024 (logior (ash (aref *ym-reg* #x24) 2) (logand (aref *ym-reg* #x25) 3))) +ym-sample-clocks+))

(defun ym-b-period ()
  (* (- 256 (aref *ym-reg* #x26)) 16 +ym-sample-clocks+))

(defun ym-catch-up ()
  "the running timers' overflows up to now: their flags (when enabled) and their next overflow"
  (when (and (logbitp 0 *ym-ctl*) (>= *now* *ym-a-next*))
    (let ((p (ym-a-period)))
      (declare (type u64 p))
      (setq *ym-a-next* (+ *ym-a-next* (* p (+ (floor (- *now* *ym-a-next*) p) 1))))
      (when (logbitp 2 *ym-ctl*) (setq *ym-status* (logior *ym-status* 1)))))
  (when (and (logbitp 1 *ym-ctl*) (>= *now* *ym-b-next*))
    (let ((p (ym-b-period)))
      (declare (type u64 p))
      (setq *ym-b-next* (+ *ym-b-next* (* p (+ (floor (- *now* *ym-b-next*) p) 1))))
      (when (logbitp 3 *ym-ctl*) (setq *ym-status* (logior *ym-status* 2)))))
  nil)

(defun ym-ctl-write (v)
  "register 27h: a timer loaded from 0 to 1 starts, the reset bits clear the flags"
  (declare (type u8 v))
  (ym-catch-up)
  (when (and (logbitp 0 v) (not (logbitp 0 *ym-ctl*))) (setq *ym-a-next* (+ *now* (ym-a-period))))
  (when (and (logbitp 1 v) (not (logbitp 1 *ym-ctl*))) (setq *ym-b-next* (+ *now* (ym-b-period))))
  (when (logbitp 4 v) (setq *ym-status* (logand *ym-status* 2)))
  (when (logbitp 5 v) (setq *ym-status* (logand *ym-status* 1)))
  (setq *ym-ctl* (logand v #xCF))
  nil)

(defun ym-read (a)
  "a read of port A (0-3): the status"
  (declare (type u32 a) (ignore a))
  (ym-catch-up)
  *ym-status*)

(defun ym-write (a v)
  "port A (0-3) written with V: 0 and 2 an address of part I and II, 1 and 3 a data write"
  (declare (type u32 a) (type u8 v))
  (case (logand a 3)
    (0 (setq *ym-addr* v))
    (2 (setq *ym-addr* (+ #x100 v)))
    (t (let ((r (logior (logand *ym-addr* #xFF) (if (= (logand a 3) 3) #x100 0))))
         (declare (type u16 r))
         (setf (aref *ym-reg* r) v)
         (when (= r #x27) (ym-ctl-write v)))))
  nil)

(defun psg-write (v)
  (declare (type u8 v) (ignore v))
  (setq *psg-writes* (+ *psg-writes* 1))
  nil)

(defun ym-power-on ()
  (dotimes (k 512) (setf (aref *ym-reg* k) 0))
  (setq *ym-addr* 0 *ym-status* 0 *ym-ctl* 0 *ym-a-next* 0 *ym-b-next* 0 *psg-writes* 0)
  nil)
