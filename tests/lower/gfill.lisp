;;;; gfill.lisp - a large global filled with one nonzero value, lowered
;; ctil gives a global of at least 65536 leaves no initialiser when its nonzero leaves come to at
;; most 4096 stores in a constructor (gzero.lisp), and a run of 64 or more equal nonzero leaves of
;; an array is one of those stores: a loop over the run. So a table filled with one value (a cache's
;; empty tags, an erased memory card) is zero storage and a loop, not one initialiser per element.
;; Each leaf kind (integers of both signs, booleans, floats with -0.0, which is not zero), an array
;; in a struct, runs among exceptions and zeros, and the count against the 4096: *gf-edge* fits
;; with its loop as one store, *gf-over* has one store more and keeps its initialiser.
;; tests/CMakeLists.txt: lower_gfill (the values, as the lowered program reads them),
;; lower_gfill_eval (the same values from the evaluator) and lower_gfill_c (the C).
(in-package :core)

(defvar *gf-fill* (make-array 1048576 :element-type '(unsigned-byte 8) :initial-element #xA5))
(declaim (type (simple-array (unsigned-byte 8) (1048576)) *gf-fill*))

(defvar *gf-tags* (make-array 65536 :element-type '(unsigned-byte 64) :initial-element #xFFFFFFFFFFFFFFFF))
(declaim (type (simple-array (unsigned-byte 64) (65536)) *gf-tags*))

(defvar *gf-form* (make-array 65536 :element-type '(signed-byte 32) :initial-element -1))
(declaim (type (simple-array (signed-byte 32) (65536)) *gf-form*))

(defvar *gf-on* (make-array 65536 :element-type 'boolean :initial-element t))
(declaim (type (simple-array boolean (65536)) *gf-on*))

(defvar *gf-half* (make-array 65536 :element-type 'single-float :initial-element 0.5))
(declaim (type (simple-array single-float (65536)) *gf-half*))

(defvar *gf-negz* (make-array 65536 :element-type 'double-float :initial-element -0.0d0))
(declaim (type (simple-array double-float (65536)) *gf-negz*))

(defstruct (gf-box (:conc-name gfb-))
  (tag 5 :type (unsigned-byte 8))
  (tab (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 3)
   :type (simple-array (unsigned-byte 32) (65536))))

(defvar *gf-box* (make-gf-box))
(declaim (type gf-box *gf-box*))

;; one value with exceptions: a zero and a 7 inside the first run, zeros at 1000-1999, a run of
;; exactly 64 (a loop) and one of 63 (63 stores) of other values, a last element of its own
(defvar *gf-runs*
  (let ((a (make-array 70000 :element-type '(unsigned-byte 16) :initial-element #x1234)))
    (setf (aref a 0) 0 (aref a 5) 7 (aref a 69999) 9)
    (loop for i from 1000 below 2000 do (setf (aref a i) 0))
    (loop for i from 5000 below 5064 do (setf (aref a i) #x66))
    (loop for i from 6000 below 6063 do (setf (aref a i) #x77))
    a))
(declaim (type (simple-array (unsigned-byte 16) (70000)) *gf-runs*))

;; 4095 single nonzero leaves (every other element from 0) and a run of 10000: 4096 stores
(defun gf-sparse (singles)
  (declare (type (unsigned-byte 16) singles))
  (let ((a (make-array 70000 :element-type '(unsigned-byte 8) :initial-element 0)))
    (dotimes (i singles) (setf (aref a (* 2 i)) 1))
    (loop for i from 60000 below 70000 do (setf (aref a i) 9))
    a))

(defvar *gf-edge* (gf-sparse 4095))
(declaim (type (simple-array (unsigned-byte 8) (70000)) *gf-edge*))

(defvar *gf-over* (gf-sparse 4096))
(declaim (type (simple-array (unsigned-byte 8) (70000)) *gf-over*))

(defun show (what v)
  (declare (type (unsigned-byte 64) v))
  (host-write-string what)
  (host-write-string " ")
  (host-write-hex v 16)
  (host-newline))

(defun gf-u64 (x) (wrap 64 x))
(defun gf-bit (x) (if x 1 0))
(defun gf-sign (x) (ash (f64-bits x) -63))

;; the sum of the elements of ARR (N of them, each through CONV to an unsigned 64-bit value), mod 2^64
(defmacro gf-sum (arr n conv)
  `(let ((s 0))
     (declare (type (unsigned-byte 64) s))
     (dotimes (i ,n s)
       (setf s (wrap 64 (+ s (,conv (aref ,arr i))))))))

;; each index of *gf-runs* given, and its element
(defmacro gf-show-runs (&rest idx)
  `(progn ,@(mapcar (lambda (i) `(progn (host-write-dec ,i) (host-write-string " ") (show "runs" (aref *gf-runs* ,i))))
                    idx)))

(define-entry main "main" ()
  (show "fill sum" (gf-sum *gf-fill* 1048576 gf-u64))
  (show "fill 0" (aref *gf-fill* 0))
  (show "fill 1048575" (aref *gf-fill* 1048575))
  (show "tags sum" (gf-sum *gf-tags* 65536 gf-u64))
  (show "tags 65535" (aref *gf-tags* 65535))
  (show "form sum" (gf-sum *gf-form* 65536 gf-u64))
  (show "form 0" (wrap 64 (aref *gf-form* 0)))
  (show "on sum" (gf-sum *gf-on* 65536 gf-bit))
  (show "half sum" (gf-sum *gf-half* 65536 f32-bits))
  (show "half 65535" (f32-bits (aref *gf-half* 65535)))
  (show "negz signs" (gf-sum *gf-negz* 65536 gf-sign))
  (show "negz 0" (f64-bits (aref *gf-negz* 0)))
  (show "box tag" (gfb-tag *gf-box*))
  (show "box sum" (gf-sum (gfb-tab *gf-box*) 65536 gf-u64))
  (show "runs sum" (gf-sum *gf-runs* 70000 gf-u64))
  (gf-show-runs 0 1 4 5 6 999 1000 1999 2000 4999 5000 5063 5064 5999 6000 6062 6063 69998 69999)
  (show "edge sum" (gf-sum *gf-edge* 70000 gf-u64))
  (show "over sum" (gf-sum *gf-over* 70000 gf-u64)))
