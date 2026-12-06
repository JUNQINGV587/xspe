;;;; paged.lisp - a DEFINE-PAGED function computed once for each page in a loop that stores nothing
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;; PG-LOOK maps a page through a table and keeps the offset (as an SMMU's
;; translation does). In PG-SUM's loop, which stores nothing, ctil opens its
;; scope and the calls of a page after the first take the table of the call
;; (lower_paged_c checks the C). PG-SUM-STORE's loop changes the table: no
;; scope, each call computed. A call outside a loop is computed. The values
;; are ECL's (lower_paged). tests/CMakeLists.txt.
(in-package :core)

(defvar *pg-tab* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 32) (16)) *pg-tab*))

(defun pg-look (base va)
  "VA through the table from BASE: the page's frame, VA's offset"
  (declare (type (unsigned-byte 32) base) (type (unsigned-byte 64) va))
  (logior (ash (aref *pg-tab* (logand (+ base (ash va -12)) 15)) 12) (logand va #xFFF)))
(define-paged pg-look 1 12)

(defun pg-look-st (base va)
  "the same, called where the table changes"
  (declare (type (unsigned-byte 32) base) (type (unsigned-byte 64) va))
  (logior (ash (aref *pg-tab* (logand (+ base (ash va -12)) 15)) 12) (logand va #xFFF)))
(define-paged pg-look-st 1 12)

(defun pg-sum (n)
  "the sum of N addresses 1000 bytes apart, the outer loop's pages seen again"
  (declare (type (unsigned-byte 32) n))
  (let ((s 0))
    (declare (type (unsigned-byte 64) s))
    (dotimes (k 3)
      (dotimes (i n)
        (setq s (logand (+ s (pg-look (if (= k 2) 1 0) (* i 1000))) #xFFFFFFFFFFFF))))
    s))

(defun pg-sum-store (n)
  "the same while the loop changes the table"
  (declare (type (unsigned-byte 32) n))
  (let ((s 0))
    (declare (type (unsigned-byte 64) s))
    (dotimes (i n)
      (setf (aref *pg-tab* (logand i 15)) (logand (* i 7) #xFFFF))
      (setq s (logand (+ s (pg-look-st 0 (* i 1000))) #xFFFFFFFFFFFF)))
    s))

(define-entry main "main" ()
  (dotimes (i 16) (setf (aref *pg-tab* i) (+ #x100 (* i 3))))
  (host-write-string "sum ") (host-write-udec (pg-sum 50)) (host-newline)
  (host-write-string "store ") (host-write-udec (pg-sum-store 50)) (host-newline)
  (host-write-string "again ") (host-write-udec (pg-sum 50)) (host-newline)
  (host-write-string "outside ") (host-write-udec (pg-look 1 #x12345)) (host-newline)
  0)

#-ctil (main)
