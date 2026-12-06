;;;; rtc.lisp - the DS's clock: the date and time the RTC gives, and the RTC chip's serial port for an ARM7 that runs its program.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2016-2026 melonDS team
;;;; Copyright 2026 the ScarletNX contributors
;;;;
;;;; The clock (CLOCK-DATE) is the host's, in UTC (the platform gives no time
;;;; zone), or with --deterministic 2026-01-01 00:00:00 and the guest's time
;;;; since the boot. The HLE ARM7 answers the SDK's clock service with it
;;;; (arm7/pxi.lisp); an ARM7 that runs its program reads the RTC chip on
;;;; RTC 04000138h, a port of [MELONDS] src/RTC.cpp (GPL-3.0-or-later, the
;;;; DS's part): bit 0 data, 1 the clock, 2 the chip select, 4 bit 0 written
;;;; (else read). With the select high, each low clock writes or reads a bit
;;;; of the byte, from bit 0. The first byte is the command (written 0110
;;;; then the command's 3 bits and the read bit, or reversed), then its data:
;;;;
;;;;   0  status register 1: bit 1 24-hour mode (0 at the reset), its bits
;;;;      4-7 cleared by a read; bit 0 written resets the chip
;;;;   4  status register 2 (the alarms' interrupts: kept, never asked)
;;;;   2  the date and time, 7 BCD bytes: year (2000-2099), month, day, the
;;;;      day of the week (0 Sunday), hour (bit 6 the afternoon), minute,
;;;;      second; 6 the time alone, its last 3
;;;;   1, 5  the alarms, 3 bytes; 3 the clock's adjustment; 7 a free register
;;;;
;;;; The date and time are the clock's at the command; a date or time the
;;;; program writes is not kept (said once): the clock is the host's.

(in-package :sys.nds)

;; the host's clock in microseconds (CLOCK 1: the time of day, since 1970-01-01 UTC)
(defhost host-time-usec ((clock u32)) u64 0)

(defun bcd (v) (declare (type u32 v)) (logior (ash (floor v 10) 4) (mod v 10)))

(defun clock-seconds ()
  "the seconds since 1970-01-01 00:00:00 UTC: the host's, or with --deterministic 2026-01-01 and the guest's time"
  (if (= *board-deterministic* 1)
      (+ 1767225600 (floor *cycles* +bus-hz+))
      (floor (host-time-usec 1) 1000000)))

(declaim (type (simple-array u8 (7)) *clock-bytes*))
(defparameter *clock-bytes* (make-array 7 :element-type 'u8 :initial-element 0))

(defun clock-date (mode24)
  "the clock's date and time into *CLOCK-BYTES*, as the RTC gives them: BCD, the afternoon's bit in the hour, the
   hour 0-23 with MODE24 1, else 0-11"
  (declare (type u8 mode24))
  (let* ((secs (clock-seconds)) (days (floor secs 86400)) (tod (mod secs 86400))
         ;; the civil date of DAYS since 1970-01-01 (H. Hinnant's days_from_civil, inverted)
         (z (+ days 719468)) (era (floor z 146097)) (doe (- z (* era 146097)))
         (yoe (floor (- doe (floor doe 1460) (- (floor doe 36524)) (floor doe 146096)) 365))
         (doy (- doe (- (+ (* 365 yoe) (floor yoe 4)) (floor yoe 100))))
         (mp (floor (+ (* 5 doy) 2) 153)) (d (+ (- doy (floor (+ (* 153 mp) 2) 5)) 1))
         (m (if (< mp 10) (+ mp 3) (- mp 9))) (y (+ yoe (* era 400) (if (<= m 2) 1 0)))
         (hour (floor tod 3600)) (pm (if (>= hour 12) #x40 0)))
    (declare (type u64 secs days tod z era doe yoe doy mp d m y hour) (type u32 pm))
    (setf (aref *clock-bytes* 0) (bcd (mod y 100)) (aref *clock-bytes* 1) (bcd m) (aref *clock-bytes* 2) (bcd d)
          (aref *clock-bytes* 3) (mod (+ days 4) 7)
          (aref *clock-bytes* 4) (logior (bcd (if (or (= mode24 1) (< hour 12)) hour (- hour 12))) pm)
          (aref *clock-bytes* 5) (bcd (floor (mod tod 3600) 60)) (aref *clock-bytes* 6) (bcd (mod tod 60))))
  nil)

;;; ---- the RTC chip's serial port --------------------------------------------------------------------------

(declaim (type u16 *rtc-io*) (type u8 *rtc-in* *rtc-in-bit* *rtc-out-bit* *rtc-out-pos* *rtc-cmd* *rtc-status1*
                                      *rtc-status2* *rtc-adjust* *rtc-free*)
         (type u32 *rtc-in-pos*) (type (simple-array u8 (8)) *rtc-out*) (type (simple-array u8 (6)) *rtc-alarms*))
(defparameter *rtc-io* 0)
(defparameter *rtc-in* 0)
(defparameter *rtc-in-bit* 0)
(defparameter *rtc-in-pos* 0)
(defparameter *rtc-out* (make-array 8 :element-type 'u8 :initial-element 0))
(defparameter *rtc-out-bit* 0)
(defparameter *rtc-out-pos* 0)
(defparameter *rtc-cmd* 0)
(defparameter *rtc-status1* 0)
(defparameter *rtc-status2* 0)
(defparameter *rtc-alarms* (make-array 6 :element-type 'u8 :initial-element 0))
(defparameter *rtc-adjust* 0)
(defparameter *rtc-free* 0)

(defun rtc-reset ()
  (setq *rtc-io* 0 *rtc-in* 0 *rtc-in-bit* 0 *rtc-in-pos* 0 *rtc-out-bit* 0 *rtc-out-pos* 0 *rtc-cmd* 0
        *rtc-status1* 0 *rtc-status2* 0 *rtc-adjust* 0 *rtc-free* 0)
  (dotimes (i 8) (setf (aref *rtc-out* i) 0))
  (dotimes (i 6) (setf (aref *rtc-alarms* i) 0))
  nil)

(defun rtc-command-read ()
  "a read command: its bytes into *RTC-OUT*"
  (let ((c (logand *rtc-cmd* #x70)))
    (case c
      (#x00 (setf (aref *rtc-out* 0) *rtc-status1*) (setq *rtc-status1* (logand *rtc-status1* #x0F)))
      (#x40 (setf (aref *rtc-out* 0) *rtc-status2*))
      ((#x20 #x60)
       (clock-date (ldb (byte 1 1) *rtc-status1*))
       (if (= c #x20)
           (dotimes (i 7) (setf (aref *rtc-out* i) (aref *clock-bytes* i)))
           (dotimes (i 3) (setf (aref *rtc-out* i) (aref *clock-bytes* (+ 4 i))))))
      (#x10 (dotimes (i 3) (setf (aref *rtc-out* i) (aref *rtc-alarms* i))))
      (#x50 (dotimes (i 3) (setf (aref *rtc-out* i) (aref *rtc-alarms* (+ 3 i)))))
      (#x30 (setf (aref *rtc-out* 0) *rtc-adjust*))
      (t (setf (aref *rtc-out* 0) *rtc-free*))))
  nil)

(defun rtc-command-write (v)
  "byte *RTC-IN-POS* (from 1) of a write command"
  (declare (type u8 v))
  (let ((n *rtc-in-pos*))
    (case (logand *rtc-cmd* #x70)
      (#x00 (when (= n 1)
              (when (logbitp 0 v) (setq *rtc-status1* 0 *rtc-status2* 0))
              (setq *rtc-status1* (logior (logand *rtc-status1* #xF0) (logand v #x0E)))))
      (#x40 (when (= n 1) (setq *rtc-status2* v)))
      ((#x20 #x60) (when (once 7) (say 1 "nds: the ARM7 sets the RTC's date or time: the clock stays the host's")))
      (#x10 (when (<= n 3) (setf (aref *rtc-alarms* (- n 1)) v)))
      (#x50 (when (<= n 3) (setf (aref *rtc-alarms* (+ 2 n)) v)))
      (#x30 (when (= n 1) (setq *rtc-adjust* v)))
      (t (when (= n 1) (setq *rtc-free* v)))))
  nil)

(defun rtc-byte-in (v)
  (declare (type u8 v))
  (if (= *rtc-in-pos* 0)
      (progn
        ;; 0110 first: the command's bits reversed (bit 0 the read bit)
        (setq *rtc-cmd* (if (= (logand v #xF0) #x60)
                            (logior (ash (ldb (byte 1 0) v) 7) (ash (ldb (byte 1 1) v) 6) (ash (ldb (byte 1 2) v) 5)
                                    (ash (ldb (byte 1 3) v) 4) 6)
                            v))
        (when (logbitp 7 *rtc-cmd*) (rtc-command-read)))
      (when (= (logand *rtc-cmd* #x0F) 6) (rtc-command-write v)))
  nil)

(defun rtc-read () *rtc-io*)

(defun rtc-write (val byte)
  "RTC written: VAL (BYTE 1: its low byte alone)"
  (declare (type u32 val) (type u8 byte))
  (let ((v (if (= byte 1) (logior (logand val #xFF) (logand *rtc-io* #xFF00)) (logand val #xFFFF))))
    (declare (type u32 v))
    (when (logbitp 2 v)
      (if (not (logbitp 2 *rtc-io*))
          ;; the select rises: a transfer begins
          (progn (setq *rtc-in* 0 *rtc-in-bit* 0 *rtc-in-pos* 0 *rtc-out-bit* 0 *rtc-out-pos* 0)
                 (dotimes (i 8) (setf (aref *rtc-out* i) 0)))
          (unless (logbitp 1 v)
            (if (logbitp 4 v)
                (progn
                  (when (logbitp 0 v) (setq *rtc-in* (logior *rtc-in* (ash 1 *rtc-in-bit*))))
                  (setq *rtc-in-bit* (+ *rtc-in-bit* 1))
                  (when (= *rtc-in-bit* 8)
                    (rtc-byte-in *rtc-in*)
                    (setq *rtc-in-bit* 0 *rtc-in* 0 *rtc-in-pos* (+ *rtc-in-pos* 1))))
                (progn
                  (setq *rtc-io* (logior (logand *rtc-io* #xFFFE)
                                         (ldb (byte 1 *rtc-out-bit*) (aref *rtc-out* *rtc-out-pos*))))
                  (setq *rtc-out-bit* (+ *rtc-out-bit* 1))
                  (when (= *rtc-out-bit* 8)
                    (setq *rtc-out-bit* 0)
                    (when (< *rtc-out-pos* 7) (setq *rtc-out-pos* (+ *rtc-out-pos* 1)))))))))
    (setq *rtc-io* (if (logbitp 4 v) v (logior (logand *rtc-io* 1) (logand v #xFFFE)))))
  nil)
