;;;; fpuprog.lisp - an SH-4 FPU program, assembled by sh-assemble, run by every model with an FPU (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program (FPSCR #x00040000: DN 1, RM to nearest): FR1 = 1.0,
;;;; FR2 = 3.0 (FLOAT of 3), FR3 = FR1 / FR2 (#x3EAAAAAB), FR4 = FR3 * FR2
;;;; (#x3F800000), FPUL = FTRC(FR2 * FR2 + FR1) = 10; FSCA of FPUL =
;;;; #x2000 (an eighth of a turn) into FR6, FR7; FIPR of FV0 and FV4 into
;;;; FR7; FSRRA of FR2; in double precision DR8 = 1.0 / 3.0; then SLEEP.
;;;; The registers are printed: the lowered C must give the same.

(in-package :isa.sh)

(defconstant +forg+ #x1000)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *fpu-forms*
    '((fldi1.frn 1) (mov.i.n 0 3) (lds.m.fpul 0) (float.fpul.frn 2)
      (fmov.frm.frn 3 1) (fdiv.frm.frn 3 2) (fmov.frm.frn 4 3) (fmul.frm.frn 4 2)
      (fmov.frm.frn 5 2) (fmul.frm.frn 5 2) (fadd.frm.frn 5 1) (ftrc.frn.fpul 5) (sts.fpul.n 9)
      (mov.l.disppc.n 0 angle) (lds.m.fpul 0) (fsca.fpul.drn 3)
      (fldi1.frn 0) (fipr.fvm.fvn 1 0)
      (fmov.frm.frn 8 2) (fsrra.frn 8)
      (mov.l.disppc.n 0 prbit) (lds.m.fpscr 0)
      (mov.i.n 0 1) (lds.m.fpul 0) (float.fpul.frn 10) (mov.i.n 0 3) (lds.m.fpul 0) (float.fpul.frn 12)
      (fdiv.frm.frn 10 12)
      (sleep)
      (.align4) angle (.long #x2000) prbit (.long #x00080000))))

(defun fshow (name v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 8))

(defmacro fpu-models () `',(remove-if-not (lambda (m) (model-prop (sh-model-isa m) :fpu)) (sh-models)))

(defmacro define-fcpus ()
  `(progn
     ,@(loop for m in (fpu-models)
             for v = (intern (format nil "*FCPU-~A*" m) :isa.sh)
             collect `(defvar ,v (make-sh))
             collect `(declaim (type sh ,v)))))
(define-fcpus)

(defmacro store-fwords (m forms at order)
  `(progn ,@(loop for w in (sh-assemble m forms at) for a from at by 2
                  collect `(mem-write 16 ,a ,w ,order))))

(defmacro run-fmodels ()
  `(progn
     ,@(loop for m in (fpu-models)
             for order = (if (eq (model-prop (sh-model-isa m) :endian) :big) :be :le)
             collect `(let ((cpu ,(intern (format nil "*FCPU-~A*" m) :isa.sh)))
                        (store-fwords ,m ,*fpu-forms* ,+forg+ ,order)
                        (,(sh-sym m 'start) cpu +forg+ #x8000)
                        (setf (sh-fpscr cpu) #x00040000)
                        (let ((n (,(sh-sym m 'run) cpu 100)))
                          (host-write-string ,(format nil "~(~4A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " stop ")
                          (host-write-dec (sh-stop cpu)))
                        (dotimes (i 8) (fshow "fr" (aref (sh-fr cpu) i)))
                        (host-newline)
                        (host-write-string "    ")
                        (loop for i from 8 below 14 do (fshow "fr" (aref (sh-fr cpu) i)))
                        (fshow "fpul" (sh-fpul cpu))
                        (fshow "r9" (aref (sh-r cpu) 9))
                        (fshow "fpscr" (sh-fpscr cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-fmodels))

#-ctil (main)
