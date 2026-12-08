;; SPDX-License-Identifier: GPL-3.0-or-later
;; a large global's array slot shorter than the slot's type: the constructor of the large globals
;; (lower.c gzero_stores) left the rest zero; refused as any global initialiser of another length is
(in-package :core)
(defstruct (gs (:conc-name gs-))
  (tab (make-array 70000 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (80000))))
(defvar *gs* (let ((x (make-gs))) (setf (aref (gs-tab x) 3) 1) x))
(declaim (type gs *gs*))
(define-entry main "main" () (host-write-dec (aref (gs-tab *gs*) 3)) (host-newline))
