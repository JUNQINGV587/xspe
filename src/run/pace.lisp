;;;; pace.lisp - a machine's virtual clock kept to the host's real one.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A machine keeps time on a virtual clock (microseconds) that advances with
;;;; the instructions it runs and jumps forward while it idles. Run as fast
;;;; as the host goes, that clock races ahead of real time; paced, the run
;;;; loop never lets it get more than *PACE-SLACK* ahead:
;;;;
;;;;   (pace-reset v)     now is virtual time V
;;;;   (pace-limit)       the virtual time the machine may run to right now
;;;;   (pace-wait v)      sleep until real time has caught up with virtual V
;;;;
;;;; A machine slower than real time is never held back: its clock just
;;;; falls behind (the game runs slowly, as on a loaded console), and never
;;;; tries to catch up later.

(in-package :run)

(declaim (type u64 *pace-start* *pace-virtual* *pace-slack*))
(defparameter *pace-start* 0)      ; real microseconds at the reset
(defparameter *pace-virtual* 0)    ; the virtual time at the reset
(defparameter *pace-slack* 2000)   ; how far ahead of real time the virtual clock may be

(defun pace-real-usec ()
  "real microseconds since the reset"
  (wrap 64 (- (host-real-usec) *pace-start*)))

(defun pace-reset (virtual)
  (declare (type u64 virtual))
  (setq *pace-start* (host-real-usec) *pace-virtual* virtual)
  nil)

(defun pace-limit ()
  "the virtual time the machine may run to now"
  (wrap 64 (+ *pace-virtual* (pace-real-usec) *pace-slack*)))

(defun pace-wait (virtual)
  "sleep until real time has caught up with VIRTUAL, less the slack"
  (declare (type u64 virtual))
  (let ((due (if (> virtual *pace-virtual*) (- virtual *pace-virtual*) 0))
        (real (pace-real-usec)))
    (when (> due (+ real *pace-slack*))
      (host-sleep-usec (- due real)))
    nil))
