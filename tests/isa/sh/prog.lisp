;;;; prog.lisp - a SuperH program, assembled by sh-assemble, run by every model (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program: a loop (R1 = 10 + 9 + ... + 1 = 55), a PC-relative
;;;; literal (R2 = 1000) times 7 by MULU.W (R4 = 7000), BSR to a subroutine
;;;; with work in both delay slots (R5 = 5 + 1 = 6), TRAPA #32 to a handler
;;;; at #x4100 that sets R8 = 7 (R8: not banked, as the handler of level
;;;; 3 and 4 runs in bank 1) and returns with RTE (level 1, 2: vector 32
;;;; of VBR = #x4000; level 3, 4: VBR + #x100), a push and pop (R7 = 55),
;;;; then SLEEP. Every model gives the same registers.

(in-package :isa.sh)

(defconstant +org+ #x1000)
(defconstant +vbr+ #x4000)
(defconstant +handler+ #x4100)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *prog-forms*
    '((mov.i.n 0 10) (mov.i.n 1 0)
      top (add.m.n 1 0) (add.i.n 0 -1) (tst.m.n 0 0) (bf.d top)
      (mov.l.disppc.n 2 lit) (mov.i.n 3 7) (mulu.w.m.n 2 3) (sts.macl.n 4)
      (bsr.d sub) (mov.i.n 5 5)
      (trapa.i 32)
      (mov.l.m.pdn 15 1) (mov.l.pim.n 7 15)
      (sleep)
      sub (rts) (add.i.n 5 1)
      (.align4) lit (.long 1000)))
  (defparameter *handler-forms* '((mov.i.n 8 7) (rte) (nop)))
  (defun prog-order (m) (if (eq (model-prop (sh-model-isa m) :endian) :big) :be :le)))

(defun show-reg (name v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 8))

(defmacro define-cpus ()
  `(progn
     ,@(loop for m in (sh-models)
             for v = (intern (format nil "*CPU-~A*" m) :isa.sh)
             collect `(defvar ,v (make-sh))
             collect `(declaim (type sh ,v)))))
(define-cpus)

;; the words of FORMS for model M stored from AT, in M's byte order
(defmacro store-words (m forms at)
  (let ((ws (sh-assemble m forms at)))
    `(progn ,@(loop for w in ws for a from at by 2
                    collect `(mem-write 16 ,a ,w ,(prog-order m))))))

(defmacro run-models ()
  `(progn
     ,@(loop for m in (sh-models)
             for order = (prog-order m)
             collect `(let ((cpu ,(intern (format nil "*CPU-~A*" m) :isa.sh)))
                        (store-words ,m ,*prog-forms* ,+org+)
                        (store-words ,m ,*handler-forms* ,+handler+)
                        (mem-write 32 ,(+ +vbr+ (* 4 32)) ,+handler+ ,order)
                        (,(sh-sym m 'start) cpu +org+ #x8000)
                        (setf (sh-vbr cpu) +vbr+)
                        (let ((n (,(sh-sym m 'run) cpu 100)))
                          (host-write-string ,(format nil "~(~4A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " stop ")
                          (host-write-dec (sh-stop cpu)))
                        (dotimes (r 9)
                          (show-reg "r" (aref (sh-r cpu) r)))
                        (host-newline)
                        (host-write-string "    ")
                        (show-reg "r15" (aref (sh-r cpu) 15))
                        (show-reg "sr" (sh-sr cpu))
                        (show-reg "pc" (sh-pc cpu))
                        (show-reg "pr" (sh-pr cpu))
                        (show-reg "macl" (sh-macl cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
