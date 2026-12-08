;; SPDX-License-Identifier: GPL-3.0-or-later
;; HOOK defined again under its notinline mark is taken; PLAIN, defined again without it, is refused, both files
;; named (#798).
(in-package :fa)
(declaim (notinline hook))
(defun hook () :machine)
(format t "hook ~a~%" (hook))
(defun plain () 2)
(format t "plain ~a~%" (plain))
