;;;; util.lisp - helpers of the USSE tests: random numbers, checks, programs in guest memory.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.usse)

(defvar *seed* 20261203)
(defun rnd (bits)
  "a deterministic pseudo-random integer of BITS bits"
  (let ((r 0))
    (loop for i below (ceiling bits 31)
          do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 31) *seed*)))
    (ldb (byte bits 0) r)))

(defvar *checks* 0)
(defun check (what got want)
  (incf *checks*)
  (unless (equal got want)
    (error "FAILED: ~A: got ~S, want ~S" what got want)))

(defvar *cpu* (make-usse))
(defconstant +prog+ #x10000)

(defun put-prog (words &optional (addr +prog+))
  (loop for w in words for i from 0 do (mem-write 64 (+ addr (* 8 i)) w :le)))

(defun run-prog (words &key (fragment 0) (reset t) (limit 1000))
  "run WORDS on *CPU* (reset first unless RESET is nil) -> the exception code"
  (when reset (usse-reset *cpu* fragment))
  (put-prog words)
  (setf (usse-steps *cpu*) 0)
  (usse-run *cpu* +prog+ (length words) limit)
  (usse-exc *cpu*))

(defun f (x) (f32-bits (float x 1.0)))
(defun bank-floats (bank from n)
  (loop for i from from below (+ from n) collect (bits-f32 (aref bank i))))
(defun set-floats (bank from &rest xs)
  (loop for x in xs for i from from do (setf (aref bank i) (f x))))
(defun halves (a b) (logior (fcvt :f16 :f32 :rne (f a)) (ash (fcvt :f16 :f32 :rne (f b)) 16)))
(defun half-floats (w) (list (bits-f32 (fcvt :f32 :f16 :rne (ldb (byte 16 0) w)))
                             (bits-f32 (fcvt :f32 :f16 :rne (ldb (byte 16 16) w)))))
