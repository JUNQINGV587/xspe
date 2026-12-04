;;;; run.lisp - helpers of the Alpha tests: a program in memory, a step of a model, the checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.alpha)

(defvar *fails* 0)
(defvar *checks* 0)

(defun mfn (m suffix)
  "the function M-SUFFIX of model M (a keyword): ev6-step ..."
  (symbol-function (intern (format nil "~A-~A" m suffix) :isa.alpha)))

(defun poke-words (at words)
  "WORDS (32-bit) into memory from AT, little-endian"
  (loop for w in words for a from at by 4 do (mem-write 32 a w :le))
  at)

(defun setup (m words &key (pc #x1000))
  "a fresh CPU of model M at PC, WORDS at PC; -> the CPU"
  (poke-words pc words)
  (let ((cpu (make-alpha)))
    (funcall (mfn m "START") cpu pc)
    cpu))

(defun steps (m cpu &optional (n 1))
  "up to N steps of CPU, until an exception is pending or it stops"
  (funcall (mfn m "RUN") cpu n)
  cpu)

(defun rr (cpu n) (aref (alpha-r cpu) n))
(defun set-rr (cpu n v) (setf (aref (alpha-r cpu) n) (ldb (byte 64 0) v)))
(defun fr (cpu n) (aref (alpha-f cpu) n))
(defun set-fr (cpu n v) (setf (aref (alpha-f cpu) n) (ldb (byte 64 0) v)))

(defun want (m what got expected)
  (let ((e (ldb (byte 64 0) expected)))
    (incf *checks*)
    (format t "~(~5A~) ~44A ~16,'0X~:[  WRONG, want ~16,'0X~;~]~%" m what got (= got e) e)
    (unless (= got e) (incf *fails*))))

(defun summary ()
  (format t "~D checks, ~D wrong~%" *checks* *fails*))
