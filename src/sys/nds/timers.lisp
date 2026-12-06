;;;; timers.lisp - the ARM9's four timers: 04000100h-0400010Fh.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; TMxCNT_L (the count read, the reload written) and TMxCNT_H (bits 0-1 the
;;;; prescaler: the bus clock / 1, 64, 256, 1024; bit 2 count-up: the timer
;;;; counts the one below it's overflows (not timer 0); bit 6 an interrupt at
;;;; overflow; bit 7 running) (GBATEK "DS Timers" *(unverified)*). As
;;;; [SCARLETNX-NDS] src/nds/board/timers.c: a timer that counts the clock is
;;;; not stepped; its count is the cycles since it was last set, and its
;;;; overflow an event at the cycle it comes (sched.lisp). A count-up timer
;;;; steps at the overflows of the one below it. Starting a timer loads its
;;;; reload.

(in-package :sys.nds)

(declaim (type (simple-array u16 (4)) *tm-reload* *tm-control*)
         (type (simple-array u32 (4)) *tm-counter*) (type (simple-array u64 (4)) *tm-since*))
(defparameter *tm-reload* (make-array 4 :element-type 'u16 :initial-element 0))
(defparameter *tm-control* (make-array 4 :element-type 'u16 :initial-element 0))
(defparameter *tm-counter* (make-array 4 :element-type 'u32 :initial-element 0))
(defparameter *tm-since* (make-array 4 :element-type 'u64 :initial-element 0))

(defmacro tm-shift (c) `(case (logand ,c 3) (0 0) (1 6) (2 8) (t 10)))
(defmacro tm-runs (c) `(logbitp 7 ,c))
(defmacro tm-up (i c) `(and (/= ,i 0) (logbitp 2 ,c)))

(defun tm-sync (i)
  "timer I's count brought to now"
  (declare (type u8 i))
  (let ((c (aref *tm-control* i)))
    (if (or (not (tm-runs c)) (tm-up i c))
        (setf (aref *tm-since* i) *cycles*)
        (let* ((sh (tm-shift c)) (ticks (ash (- *cycles* (aref *tm-since* i)) (- sh))))
          (declare (type u64 ticks))
          (setf (aref *tm-counter* i) (logand (+ (aref *tm-counter* i) ticks) #xFFFF)
                (aref *tm-since* i) (+ (aref *tm-since* i) (ash ticks sh))))))
  nil)

(defun tm-arm (i)
  "timer I's overflow event"
  (declare (type u8 i))
  (let ((c (aref *tm-control* i)))
    (board-schedule (+ +ev-timer0+ i)
                  (if (and (tm-runs c) (not (tm-up i c)))
                      (+ (aref *tm-since* i) (ash (- #x10000 (aref *tm-counter* i)) (tm-shift c)))
                      +ev-never+)))
  nil)

(defun timer-read (i)
  (declare (type u8 i))
  (tm-sync i)
  (logand (aref *tm-counter* i) #xFFFF))

(defun timer-write-reload (i v)
  (declare (type u8 i) (type u16 v))
  (tm-sync i)
  (setf (aref *tm-reload* i) v)
  (tm-arm i)
  nil)

(defun timer-write-control (i v)
  (declare (type u8 i) (type u16 v))
  (tm-sync i)
  (let ((ran (tm-runs (aref *tm-control* i))))
    (setf (aref *tm-control* i) (logand v #xC7))
    (when (and (not ran) (tm-runs (aref *tm-control* i)))
      (setf (aref *tm-counter* i) (aref *tm-reload* i)))
    (setf (aref *tm-since* i) *cycles*))
  (tm-arm i)
  nil)

(defun tm-overflow (i)
  "timer I overflowed: its reload, its interrupt, the next timer's count-up (stepped in turn, no recursion)"
  (declare (type u8 i))
  (let ((k i) (go-on t))
    (declare (type u8 k))
    (loop while go-on
          do (setf (aref *tm-counter* k) (aref *tm-reload* k))
             (when (logbitp 6 (aref *tm-control* k)) (board-irq-raise (+ +irq-timer0+ k)))
             (setq go-on nil)
             (when (< k 3)
               (let ((c (aref *tm-control* (+ k 1))))
                 (when (and (tm-runs c) (logbitp 2 c))
                   (setf (aref *tm-counter* (+ k 1)) (+ (aref *tm-counter* (+ k 1)) 1))
                   (when (> (aref *tm-counter* (+ k 1)) #xFFFF)
                     (setq k (+ k 1) go-on t)))))))
  nil)

(defun timer-event (i at)
  "timer I's overflow event, due at AT"
  (declare (type u8 i) (type u64 at))
  (setf (aref *tm-since* i) at)
  (tm-overflow i)
  (tm-arm i)
  nil)

(defun timers-reset ()
  (dotimes (i 4)
    (setf (aref *tm-reload* i) 0 (aref *tm-control* i) 0 (aref *tm-counter* i) 0 (aref *tm-since* i) 0)
    (board-schedule (+ +ev-timer0+ i) +ev-never+))
  nil)
