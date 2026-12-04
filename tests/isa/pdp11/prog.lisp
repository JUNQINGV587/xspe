;;;; prog.lisp - a PDP-11 program, assembled by pdp11-assemble, run by every model (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program: a SOB loop (decimal: R1 = 10 + 9 + ... + 1 = 55), a
;;;; multiply by shifts and an add (R3 = 55 * 9 = 495), JSR PC to a
;;;; subroutine (R4 = 5 + 1 = 6), TRAP 0 to a handler at 4000 that sets
;;;; R5 = 7 and returns by RTI, a push and pop (R0 = 55), then HALT. Every
;;;; model gives the same registers.

(in-package :isa.pdp11)

(defconstant +org+ #o1000)
(defconstant +handler+ #o4000)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *prog-forms*
    '((mov (imm 10) r0) (clr r1)
      top (add r0 r1) (sob r0 top)
      (mov r1 r3) (asl r3) (asl r3) (asl r3) (add r1 r3)
      (mov (imm 5) r4) (jsr pc (rel sub))
      (sys 0)
      (mov r1 (- sp)) (mov (+ sp) r0)
      (halt)
      sub (inc r4) (rts pc)))
  (defparameter *handler-forms* '((mov (imm 7) r5) (rti))))

(defun show-reg (name v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 4))

(defmacro define-cpus ()
  `(progn
     ,@(loop for m in (pdp11-models)
             for v = (intern (format nil "*CPU-~A*" m) :isa.pdp11)
             collect `(defvar ,v (make-pdp11))
             collect `(declaim (type pdp11 ,v)))))
(define-cpus)

;; the words of FORMS for model M stored from AT
(defmacro store-words (m forms at)
  (let ((ws (pdp11-assemble m forms at)))
    `(progn ,@(loop for w in ws for a from at by 2
                    collect `(mem-write 16 ,a ,w :le)))))

(defmacro run-models ()
  `(progn
     ,@(loop for m in (pdp11-models)
             collect `(let ((cpu ,(intern (format nil "*CPU-~A*" m) :isa.pdp11)))
                        (store-words ,m ,*prog-forms* ,+org+)
                        (store-words ,m ,*handler-forms* ,+handler+)
                        (mem-write 16 #o34 ,+handler+ :le)
                        (mem-write 16 #o36 #o340 :le)
                        (,(pdp11-sym m 'start) cpu +org+ #o2000)
                        (let ((n (,(pdp11-sym m 'run) cpu 200)))
                          (host-write-string ,(format nil "~(~8A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " stop ")
                          (host-write-dec (pdp11-stop cpu)))
                        (dotimes (r 7)
                          (show-reg "r" (aref (pdp11-r cpu) r)))
                        (host-newline)
                        (host-write-string "         ")
                        (show-reg "psw" (pdp11-psw cpu))
                        (show-reg "pc" (pdp11-pc cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
