;; a machine for the control mode's test (control.cmake): a frame a run, and at frame 3 a guest's console text
;; with no newline after it, as a game's TTY leaves one

(defpackage :controltest
  (:use :cl :core :lib :run))

(in-package :controltest)

(declaim (type u64 *frames*))
(defparameter *frames* 0)

(define-machine-options "IMAGE: anything (the test machine boots nothing)")

(defun machine-boot () 0)
(defun machine-frames () *frames*)

(defun machine-run (until)
  (declare (type u64 until) (ignorable until))
  (when (= *frames* 3)
    (host-write-string "tty:"))
  (setq *frames* (+ *frames* 1))
  +run-go+)

(defun machine-summary (real-us)
  (declare (type u64 real-us) (ignorable real-us))
  (say 0 "run: summary at frame " (udec *frames*))
  nil)

(define-machine-entry)
