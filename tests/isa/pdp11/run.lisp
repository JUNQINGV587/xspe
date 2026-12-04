;;;; run.lisp - helpers of the PDP-11 tests: a program in memory, a step of a model, the checks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.pdp11)

(defvar *fails* 0)
(defvar *checks* 0)

(defun mfn (m suffix)
  "the function M-SUFFIX of model M (a keyword): j11-step ..."
  (symbol-function (intern (format nil "~A-~A" m suffix) :isa.pdp11)))

(defun poke16 (a v) (mem-write 16 a v :le))
(defun peek16 (a) (mem-read 16 a :le))
(defun poke8 (a v) (mem-write 8 a v :le))
(defun peek8 (a) (mem-read 8 a :le))

(defun poke-words (at words)
  "WORDS (16-bit) into memory from AT"
  (loop for w in words for a from at by 2 do (poke16 a w))
  at)

(defun setup (m words &key (pc #o1000) (sp #o2000))
  "a fresh CPU of model M at PC (kernel mode, priority 7, SP), WORDS at PC; -> the CPU"
  (poke-words pc words)
  (let ((cpu (make-pdp11)))
    (funcall (mfn m "START") cpu pc sp)
    cpu))

(defun steps (m cpu &optional (n 1))
  (dotimes (i n) (funcall (mfn m "STEP") cpu))
  cpu)

(defun rr (cpu n) (aref (pdp11-r cpu) n))
(defun set-rr (cpu n v) (setf (aref (pdp11-r cpu) n) v))
(defun cc (cpu) (logand (pdp11-psw cpu) 15))
(defun set-cc (cpu v) (setf (pdp11-psw cpu) (logior (logand (pdp11-psw cpu) (lognot 15)) v)))

(defun want (m what got expected)
  (incf *checks*)
  (format t "~(~8A~) ~44A ~6,'0O~:[  WRONG, want ~6,'0O~;~]~%" m what got (= got expected) expected)
  (unless (= got expected) (incf *fails*)))

(defun prop (m key) (model-prop (pdp11-model-isa m) key))
(defun has (m feature) (member feature (model-features (pdp11-model-isa m))))
(defun insn-of (m name) (find name (isa-insn-list (pdp11-model-isa m)) :key #'insn-name :test #'string= ))

;; every vector V to a handler at 4000 + V, PSW 340
(defun vectors ()
  (loop for v from 4 to #o374 by 4 do (poke16 v (+ #o4000 v)) (poke16 (+ v 2) #o340)))

(defmacro with-case ((m forms &key (steps 1)) setup &body checks)
  `(let ((cpu (setup ,m (pdp11-assemble ,m ',forms #o1000))))
     (declare (ignorable cpu))
     ,@setup
     (steps ,m cpu ,steps)
     ,@checks))

(defun summary ()
  (format t "~D checks, ~D wrong~%" *checks* *fails*))
