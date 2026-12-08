;; SPDX-License-Identifier: GPL-3.0-or-later
;; A variable has one type (#798): a DECLAIM TYPE that says another type than an earlier one is refused, with both
;; places. The same type written through a DEFTYPE name is the same type.
(deftype byte8 () '(unsigned-byte 8))
(declaim (type byte8 *level*))
(defparameter *level* 3)
(declaim (type (unsigned-byte 8) *level*))
(format t "level ~a~%" *level*)
(declaim (type (unsigned-byte 32) *level*))
(format t "not reached~%")
