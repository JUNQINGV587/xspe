;;;; run.lisp - helpers of the 680x0 tests: a program in memory, a step of a model, the checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.m68k)

(defvar *fails* 0)
(defvar *checks* 0)

(defun mfn (m suffix)
  "the function M-SUFFIX of model M (a keyword): m68000-step ..."
  (symbol-function (intern (format nil "~A-~A" m suffix) :isa.m68k)))

(defun poke-words (at words)
  "WORDS (16-bit) into memory from AT"
  (loop for w in words for a from at by 2 do (mem-write 16 a w))
  at)

(defun setup (m words &key (pc #x1000) (sp #x8000))
  "a fresh CPU of model M at PC (supervisor, SP), WORDS at PC; -> the CPU"
  (declare (ignore m))
  (poke-words pc words)
  (let ((cpu (make-m68k)))
    (m68k-reset cpu pc sp)
    cpu))

(defun steps (m cpu &optional (n 1))
  (dotimes (i n) (funcall (mfn m "STEP") cpu))
  cpu)

(defun dreg (cpu n) (aref (m68k-d cpu) n))
(defun areg (cpu n) (aref (m68k-a cpu) n))
(defun set-d (cpu n v) (setf (aref (m68k-d cpu) n) v))
(defun set-a (cpu n v) (setf (aref (m68k-a cpu) n) v))
(defun ccr (cpu) (logand (m68k-sr cpu) #x1F))
(defun set-ccr (cpu v) (setf (m68k-sr cpu) (logior (logand (m68k-sr cpu) #xFF00) v)))

(defun want (m what got expected)
  (incf *checks*)
  (format t "~(~8A~) ~36A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" m what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun vectors (&rest pairs)
  "vector number, handler address pairs into the table at 0"
  (loop for (v a) on pairs by #'cddr do (mem-write 32 (* 4 v) a)))

(defun wmem (bits a v)
  "a BITS-bit write (8 16 32) of V at A"
  (ecase bits (8 (mem-write 8 a v)) (16 (mem-write 16 a v)) (32 (mem-write 32 a v))))

(defvar *cases* nil "m68k_enc's cases (enccases.cmake)")
(defun enc-case (group mn text words) (push (list group mn text words) *cases*))

(defun summary ()
  (format t "~D checks, ~D wrong~%" *checks* *fails*))
