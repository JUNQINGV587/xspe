;;;; parts.lisp - the I2C parts of the Switch's board, each a kind of the register-addressed slave.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each part is the baseline slave (i2c.lisp) with what it adds: the values
;;;; its registers hold after reset, and the registers that do something.
;;;; The register numbers and the values a driver checks come from the
;;;; parts' datasheets as [HEKATE]'s bdk/power and bdk/thermal headers name
;;;; them (the datasheets themselves were not read here: *unverified*).
;;;; A value that a datasheet would give as a measurement (a temperature,
;;;; a cell voltage, a charge) is the model's own choice of a powered
;;;; handheld on a full battery, said so where it is set.

(in-package :dev.i2c)

;;; ---- MAX77620: the PMIC ------------------------------------------------------------------------
;;; MAX77620 registers as [HEKATE] bdk/power/max77620.h names them: STATSD
;;; (14h) has a bit set for each step-down regulator that is NOT in
;;; regulation; each LDO's CFG2 (LDOn at 24h + 2n) has POK (bit 3) while it
;;; is; CID4 (5Ch) is the OTP version, 35h on the original Switch's part
;;; (max7762x.c checks it before it sets its defaults).

(defconstant +max77620-statsd+ #x14)
(defconstant +max77620-ldo0-cfg2+ #x24)
(defconstant +max77620-cid4+ #x5C)

(defun max77620-reset (bus i)
  (declare (type i2c-bus bus) (type u32 i))
  (setf (i2c-reg8 bus i +max77620-statsd+) 0)
  (dotimes (n 9)                                  ; LDO0-LDO8: in regulation
    (setf (i2c-reg8 bus i (+ +max77620-ldo0-cfg2+ (* 2 n))) #x08))
  (setf (i2c-reg8 bus i +max77620-cid4+) #x35)
  nil)

;;; ---- MAX77620's real-time clock, at its own address --------------------------------------------
;;; MAX77620 RTC registers as [HEKATE] bdk/rtc/max77620-rtc.h names them:
;;; UPDATE0 (04h): WRITE_UPDATE (bit 0) moves the written time registers
;;; (07h-0Dh) into the counter, READ_UPDATE (bit 4) the counter into them;
;;; both bits clear themselves. UPDATE1 (05h): the update done flags, UDF
;;; (bit 0) for a write update and RBUDF (bit 1) for a read update: an
;;; update request clears them and sets its own when it is done; a read
;;; does not clear them. Horizon's pcv, after a read update, polls 05h
;;; until bit 1 is set (seen in its I2C traffic: 00h, 01h, 10h and 11h each
;;; polled until its time-out, 02h and FFh taken at the first read); the
;;; datasheet's RTCUPDATE1 is not read here, so the bit names and UDF's
;;; place are *(unverified)*. The counter here is the registers themselves:
;;; no time passes on it (a clock that ticks is the machine's to add, with
;;; its time base); each update is done at once.

(defconstant +max77620-rtc-update0+ #x04)
(defconstant +max77620-rtc-update1+ #x05)

(defun max77620-rtc-reset (bus i)
  (declare (type i2c-bus bus) (type u32 i))
  (setf (i2c-reg8 bus i #x03) #x03)               ; CONTROL: binary, 24-hour
  nil)

(defun max77620-rtc-written (bus i reg)
  (declare (type i2c-bus bus) (type u32 i reg))
  (when (= reg +max77620-rtc-update0+)
    (let ((v (i2c-reg8 bus i reg)))
      (unless (= (logand v #x11) 0)
        (setf (i2c-reg8 bus i +max77620-rtc-update1+) (logior (if (logbitp 0 v) 1 0) (if (logbitp 4 v) 2 0))))
      (setf (i2c-reg8 bus i reg) (logand v #xEE))))
  nil)

;;; ---- MAX77621: a CPU or GPU regulator ----------------------------------------------------------
;;; MAX77621: CHIPID1 and CHIPID2 at 04h and 05h ([HEKATE] max7762x.h): no
;;; driver this model serves checks them, so they read 0.

(defun max77621-reset (bus i)
  (declare (type i2c-bus bus) (type u32 i) (ignorable bus i))
  nil)

;;; ---- BQ24193: the charger ----------------------------------------------------------------------
;;; BQ24193: eleven 8-bit registers, each read back as written.

(defun bq24193-reset (bus i)
  (declare (type i2c-bus bus) (type u32 i) (ignorable bus i))
  nil)

;;; ---- MAX17050: the fuel gauge ------------------------------------------------------------------
;;; MAX17050: 16-bit registers, low byte first on the bus ([HEKATE]
;;; bdk/power/max17050.h): RepSOC (06h) in 1/256 %, TEMP (08h) in 1/256 °C,
;;; VCELL (09h) and AvgVCELL (19h) in 78.125 µV *(unverified)*, AvgCurrent
;;; (0Bh). The model's battery: full (100 %), 25 °C, 4.2 V, no current.

(defun max17050-reset (bus i)
  (declare (type i2c-bus bus) (type u32 i))
  (i2c-set-reg16 bus i #x06 #x6400)               ; RepSOC 100 %
  (i2c-set-reg16 bus i #x08 #x1900)               ; TEMP 25 °C
  (i2c-set-reg16 bus i #x09 #xD200)               ; VCELL 4.2 V
  (i2c-set-reg16 bus i #x19 #xD200)               ; AvgVCELL
  nil)

;;; ---- TMP451: the temperature sensor ------------------------------------------------------------
;;; TMP451: ([HEKATE] bdk/thermal/tmp451.h): the local (PCB, 00h) and
;;; remote (SoC, 01h) temperatures in whole °C, their fractions at 15h and
;;; 10h. The model's temperatures: 30 °C on the board, 40 °C on the SoC.

(defun tmp451-reset (bus i)
  (declare (type i2c-bus bus) (type u32 i))
  (setf (i2c-reg8 bus i #x00) 30 (i2c-reg8 bus i #x01) 40)
  nil)
