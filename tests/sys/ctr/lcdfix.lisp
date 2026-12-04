;;;; lcdfix.lisp - a stand-in for the presenter's picture, so the LCDs' glue (src/sys/ctr/gpulcd.lisp) runs without one.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PRESENT package's three entries the LCDs call: the picture is an
;;;; array of 400 x 480 ARGB words, shown when PRESENT-SHOW runs.

(defpackage :present
  (:use :cl :core)
  (:export #:present-picture #:present-picture-put #:present-show))

(in-package :present)

(declaim (type (simple-array (unsigned-byte 32) (192000)) *picture*))
(defparameter *picture* (make-array 192000 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *shown* 0)

(defun present-picture (w h) (declare (ignore w h)) 1)
(defun present-picture-put (i argb) (setf (aref *picture* i) argb) nil)
(defun present-show () (setq *shown* (+ *shown* 1)) nil)
