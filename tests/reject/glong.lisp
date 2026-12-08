;; SPDX-License-Identifier: GPL-3.0-or-later
;; a large global whose vector is longer than its declared type: its element past the end was stored
;; past the C array by the constructor of the large globals (lower.c gzero_stores); refused as any
;; global initialiser of another length is
(in-package :core)
(defvar *g-long* (let ((a (make-array 90000 :element-type '(unsigned-byte 8) :initial-element 0)))
                   (setf (aref a 85000) 1)
                   a))
(declaim (type (simple-array (unsigned-byte 8) (80000)) *g-long*))
(define-entry main "main" () (host-write-dec (aref *g-long* 3)) (host-newline))
