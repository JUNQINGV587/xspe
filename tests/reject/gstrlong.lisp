;; SPDX-License-Identifier: GPL-3.0-or-later
;; a large global given as a string longer than its declared type: its byte past the end was stored past the C
;; array by the constructor of the large globals (lower.c gzero_stores); refused as any global initialiser of
;; another length is
(in-package :core)
(defvar *g-strlong* (let ((s (make-string 90000 :initial-element (code-char 0))))
                      (setf (char s 85000) #\A)
                      s))
(declaim (type (simple-array (unsigned-byte 8) (80000)) *g-strlong*))
(define-entry main "main" () (host-write-dec (aref *g-strlong* 3)) (host-newline))
