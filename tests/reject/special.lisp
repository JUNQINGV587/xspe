;; SPDX-License-Identifier: GPL-3.0-or-later
;; binding a special variable in lowered code
(in-package :core)
(defvar *d* 0)
(declaim (type (unsigned-byte 8) *d*))
(defun get-d () *d*)
(define-entry main "main" () (let ((*d* 3)) (host-write-dec (get-d))) (host-newline))
