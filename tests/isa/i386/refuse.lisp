;;;; refuse.lisp - code of the i486 model that names CMOVcc, a P6 instruction: ctil must refuse it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The golden output is the error and the exit status 1: no code can emit a form its model hasn't.

(in-package :isa.i386)

(defvar *buf* (make-array 16 :element-type '(unsigned-byte 8) :initial-element 0))
(format t "emitting cmove on the ~(~A~)~%" (i386-model))
(i386-emit *buf* 0 (i386-form-index cmove.r32.r/m32) 0 1 0)
(format t "not refused~%")
