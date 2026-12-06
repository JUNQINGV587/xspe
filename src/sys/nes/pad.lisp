;;;; pad.lisp - the NES's two controller ports: the standard controller's shift register, its strobe.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [NESDEV] "Standard controller", "Controller reading". A write to $4016
;;;; sets the strobe (bit 0) for both ports, which the 2A03's OUT0 pin gives
;;;; them at the next put cycle's start, as the APU's cycles clock that pin
;;;; [ACCURACYCOIN "Controller Strobing", errors 3-4]: while it is 1 each controller
;;;; reloads its buttons; when it falls they stay latched. A read of $4016 or
;;;; $4017 gives the next button in bit 0 (A, B, Select, Start, Up, Down, Left,
;;;; Right), then 1 once the eight are read; with the strobe on, A each time. The
;;;; port drives bits 0-4 (1-4 0 with the standard controller and nothing on the
;;;; expansion port); bits 5-7 are the data bus's (mem.lisp). The host's pad 0 is
;;;; port 1's controller, pad 1 port 2's.

(in-package :sys.nes)

(declaim (type (simple-array u8 (2)) *pad-buttons* *pad-shift* *pad-count*) (type u8 *strobe* *strobe-out*))
(defparameter *pad-buttons* (make-array 2 :element-type 'u8 :initial-element 0))   ; bit 0 A ... bit 7 Right
(defparameter *pad-shift* (make-array 2 :element-type 'u8 :initial-element 0))
(defparameter *pad-count* (make-array 2 :element-type 'u8 :initial-element 0))     ; buttons read since the latch
(defparameter *strobe* 0)               ; OUT0 as the ports see it
(defparameter *strobe-out* 0)           ; the value written, for the next put cycle

(defun pad-set (port digital)
  "the host pad's digital bits (src/lib/hosts.lisp's layout) onto PORT's eight buttons"
  (declare (type u8 port) (type u32 digital))
  (setf (aref *pad-buttons* port)
        (pad-map digital (circle 0) (cross 1) (select 2) (start 3) (up 4) (down 5) (left 6) (right 7)))   ; A B ...
  nil)

(defun pad-latch ()
  (dotimes (p 2) (setf (aref *pad-shift* p) (aref *pad-buttons* p) (aref *pad-count* p) 0))
  nil)

(defun pad-strobe (v)
  "a write to $4016: bit 0 for OUT0"
  (declare (type u8 v))
  (setq *strobe-out* (logand v 1))
  nil)

(defun pad-cycle (put)
  "a CPU cycle's start: on a put cycle (PUT 1) OUT0 takes the written strobe"
  (declare (type u8 put))
  (when (= put 1)
    (setq *strobe* *strobe-out*)
    (when (= *strobe* 1) (pad-latch)))
  nil)

(defun pad-read (port)
  "a read of port PORT's register: bit 0 its next button (bits 1-4 0)"
  (declare (type u8 port))
  (when (= *strobe* 1) (pad-latch))
  (if (>= (aref *pad-count* port) 8)
      1
      (let ((b (logand (aref *pad-shift* port) 1)))
        (declare (type u8 b))
        (when (= *strobe* 0)
          (setf (aref *pad-shift* port) (ash (aref *pad-shift* port) -1)
                (aref *pad-count* port) (+ (aref *pad-count* port) 1)))
        b)))
