;;;; psg.lisp - the Mega Drive's SN76489 PSG: three square-wave tone channels and one LFSR noise channel.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [GENSOFT] "PSG": integrated in the 315-5313 VDP, clocked at master clock
;;;; / 15 / 16 (240 master clocks per PSG tick). Four channels: three 10-bit
;;;; tone counters (0-2) and one noise channel (3, 16-bit LFSR with white or
;;;; periodic feedback, tapped at bits 0 and 3). Attenuation is 4 bits per
;;;; channel (0 loudest, 15 silent, 2 dB per step).

(in-package :sys.md)

(defconstant +psg-clocks+ 240)          ; master clocks per PSG tick (15 * 16)

(declaim (type (simple-array (unsigned-byte 16) (4)) *psg-tone* *psg-cnt*)
         (type (simple-array (unsigned-byte 8) (4)) *psg-vol* *psg-out*)
         (type (simple-array (signed-byte 16) (16)) *psg-vol-tab*)
         (type u8 *psg-latch* *psg-noise-ctrl*)
         (type u16 *psg-lfsr*)
         (type u64 *psg-writes*))

(defparameter *psg-tone* (make-array 4 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *psg-cnt* (make-array 4 :element-type '(unsigned-byte 16) :initial-element 0))
(defparameter *psg-vol* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 15))
(defparameter *psg-out* (make-array 4 :element-type '(unsigned-byte 8) :initial-element 1))
;; 2 dB per step attenuation table (0 = 2048, 15 = 0)
(defparameter *psg-vol-tab*
  (make-array 16 :element-type '(signed-byte 16)
              :initial-contents '(2048 1627 1292 1026 815 648 514 409 325 258 205 163 129 103 82 0)))
(defparameter *psg-latch* 0)            ; bits 2-1 channel, bit 0 type (0 tone/noise, 1 volume)
(defparameter *psg-noise-ctrl* 0)       ; bit 2 white noise, bits 1-0 shift rate
(defparameter *psg-lfsr* #x8000)
(defparameter *psg-writes* 0)

(defun psg-write (v)
  "write byte V to the SN76489 PSG port (C00011h / Z80 7F11h)"
  (declare (type u8 v))
  (audio-catch-up)
  (setq *psg-writes* (+ *psg-writes* 1))
  (if (logbitp 7 v)
      (let ((ch (logand (ash v -5) 3)) (typ (logand (ash v -4) 1)) (d (logand v #x0F)))
        (declare (type u8 ch typ d))
        (setq *psg-latch* (logior (ash ch 1) typ))
        (if (= typ 1)
            (setf (aref *psg-vol* ch) d)
            (if (= ch 3)
                (setq *psg-noise-ctrl* (logand d 7) *psg-lfsr* #x8000)
                (setf (aref *psg-tone* ch) (logior (logand (aref *psg-tone* ch) #x3F0) d)))))
      (let ((ch (ash *psg-latch* -1)) (typ (logand *psg-latch* 1)))
        (declare (type u8 ch typ))
        (if (= typ 1)
            (setf (aref *psg-vol* ch) (logand v #x0F))
            (if (= ch 3)
                (setq *psg-noise-ctrl* (logand v 7) *psg-lfsr* #x8000)
                (setf (aref *psg-tone* ch) (logior (logand (aref *psg-tone* ch) #x00F)
                                                   (ash (logand v #x3F) 4)))))))
  nil)

(defun psg-noise-period ()
  (case (logand *psg-noise-ctrl* 3)
    (0 #x10)
    (1 #x20)
    (2 #x40)
    (t (aref *psg-tone* 2))))

(defun psg-step-one ()
  "advance the PSG by one tick (240 master clocks)"
  (dotimes (ch 3)
    (let ((p (aref *psg-tone* ch)) (c (aref *psg-cnt* ch)))
      (declare (type u16 p c))
      (if (<= p 1)
          (setf (aref *psg-out* ch) 1)
          (if (<= c 1)
              (setf (aref *psg-cnt* ch) p (aref *psg-out* ch) (logxor (aref *psg-out* ch) 1))
              (setf (aref *psg-cnt* ch) (- c 1))))))
  ;; noise channel
  (let ((c (aref *psg-cnt* 3)))
    (declare (type u16 c))
    (if (<= c 1)
        (let ((p (psg-noise-period)))
          (declare (type u16 p))
          (setf (aref *psg-cnt* 3) (if (= p 0) 1 p))
          (let ((flip (logxor (aref *psg-out* 3) 1)))
            (declare (type u8 flip))
            (setf (aref *psg-out* 3) flip)
            (when (= flip 1)
              (let ((fb (if (logbitp 2 *psg-noise-ctrl*)
                            (logand (logxor *psg-lfsr* (ash *psg-lfsr* -3)) 1)
                            (logand *psg-lfsr* 1))))
                (declare (type u16 fb))
                (setq *psg-lfsr* (logior (ash *psg-lfsr* -1) (ash fb 15)))))))
        (setf (aref *psg-cnt* 3) (- c 1))))
  nil)

(defun psg-sample ()
  "current mixed PSG mono sample (signed, up to +-8192)"
  (let ((sum 0))
    (declare (type s32 sum))
    (dotimes (ch 3)
      (let ((amp (aref *psg-vol-tab* (aref *psg-vol* ch))))
        (declare (type s16 amp))
        (setq sum (+ sum (if (= (aref *psg-out* ch) 1) amp (- amp))))))
    (let ((namp (aref *psg-vol-tab* (aref *psg-vol* 3))))
      (declare (type s16 namp))
      (setq sum (+ sum (if (= (logand *psg-lfsr* 1) 1) namp (- namp)))))
    sum))

(defun psg-power-on ()
  (dotimes (ch 4)
    (setf (aref *psg-tone* ch) 0 (aref *psg-cnt* ch) 0 (aref *psg-vol* ch) 15 (aref *psg-out* ch) 1))
  (setq *psg-latch* 0 *psg-noise-ctrl* 0 *psg-lfsr* #x8000 *psg-writes* 0)
  nil)
