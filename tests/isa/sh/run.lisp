;;;; run.lisp - helpers of the SuperH tests: a program in memory, a step of a model, the checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.sh)

(defvar *fails* 0)
(defvar *checks* 0)

(defun mfn (m suffix)
  "the function M-SUFFIX of model M (a keyword): sh2-step ..."
  (symbol-function (intern (format nil "~A-~A" m suffix) :isa.sh)))

(defun model-order (m)
  "the byte order of model M as core's mem-read takes it"
  (if (eq (model-prop (sh-model-isa m) :endian) :big) :be :le))

(defun level (m) (model-prop (sh-model-isa m) :level))

(defun poke16 (m a v) (if (eq (model-order m) :be) (mem-write 16 a v :be) (mem-write 16 a v :le)))
(defun poke32 (m a v) (if (eq (model-order m) :be) (mem-write 32 a v :be) (mem-write 32 a v :le)))
(defun peek32 (m a) (if (eq (model-order m) :be) (mem-read 32 a :be) (mem-read 32 a :le)))
(defun peek16 (m a) (if (eq (model-order m) :be) (mem-read 16 a :be) (mem-read 16 a :le)))

(defun poke-words (m at words)
  "WORDS (16-bit) into memory from AT, in model M's order"
  (loop for w in words for a from at by 2 do (poke16 m a w))
  at)

(defun setup (m words &key (pc #x1000) (sp #x8000))
  "a fresh CPU of model M at PC (privileged, R15 = SP), WORDS at PC; -> the CPU"
  (poke-words m pc words)
  (let ((cpu (make-sh)))
    (funcall (mfn m "START") cpu pc sp)
    cpu))

(defun steps (m cpu &optional (n 1))
  (dotimes (i n) (funcall (mfn m "STEP") cpu))
  cpu)

(defun rr (cpu n) (aref (sh-r cpu) n))
(defun set-rr (cpu n v) (setf (aref (sh-r cpu) n) v))
(defun tb (cpu) (logand (sh-sr cpu) 1))
(defun set-tb (cpu v) (setf (sh-sr cpu) (logior (logand (sh-sr cpu) (lognot 1)) v)))

(defun want (m what got expected)
  (incf *checks*)
  (format t "~(~4A~) ~40A ~8,'0X~:[  WRONG, want ~8,'0X~;~]~%" m what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun summary ()
  (format t "~D checks, ~D wrong~%" *checks* *fails*))
