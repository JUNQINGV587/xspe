;;;; prog.lisp - a 680x0 program, assembled by m68k-assemble, run by every model (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program: a loop (D1 = 10 + 9 + ... + 1 = 55), DIVU.W (1000 / 7 =
;;;; 142 rem 6: #x0006008E), ABCD (#x45 + #x38 = #x83), a subroutine (D5 =
;;;; 5), TRAP #0 to a handler that sets D6 = 7 and returns with RTE, a
;;;; store and load through an absolute short address (D7 = 55), MOVEM
;;;; to and from the stack (A3 = D1, A4 = D2, A2 = A7 = #x8000 again),
;;;; ROR.B #1 of 1 (D0 = #x80), then STOP. Every model gives the same
;;;; registers.

(in-package :isa.m68k)

(defconstant +org+ #x1000)
(defparameter *prog*
  (coerce (m68k-assemble
           :m68000
           '((moveq 10 (d 0)) (moveq 0 (d 1))
             top (addl (d 0) (d 1)) (subql 1 (d 0)) (bnes top)
             (movel 1000 (d 2)) (divuw 7 (d 2))
             (moveq #x45 (d 3)) (moveq #x38 (d 4)) (abcd (d 4) (d 3))
             (bsrw sub)
             (trap 0)
             (movel (d 1) (absw #x3000)) (movel (absw #x3000) (d 7))
             (moveml (list (d 1) (d 2)) (pd 7)) (moveml (pi 7) (list (a 3) (a 4))) (moveal (a 7) (a 2))
             (moveq 1 (d 0)) (rorb 1 (d 0))
             (stop #x2700)
             sub (moveq 5 (d 5)) (rts)
             handler (moveq 7 (d 6)) (rte))
           +org+)
          'vector))
(defconstant +prog-words+ 33)
(declaim (type (simple-array (unsigned-byte 16) (33)) *prog*))
(defconstant +handler+ (+ +org+ (* 2 (- +prog-words+ 2))))

(defun show-reg (name v)
  (declare (type (unsigned-byte 32) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 8))

(defmacro define-cpus ()
  `(progn
     ,@(loop for m in (m68k-models)
             for v = (intern (format nil "*CPU-~A*" m) :isa.m68k)
             collect `(defvar ,v (make-m68k))
             collect `(declaim (type m68k ,v)))))
(define-cpus)

(defmacro run-models ()
  `(progn
     ,@(loop for m in (m68k-models)
             collect `(let ((cpu ,(intern (format nil "*CPU-~A*" m) :isa.m68k)))
                        (dotimes (i +prog-words+)
                          (mem-write 16 (+ +org+ (* 2 i)) (aref *prog* i)))
                        (mem-write 32 #x80 +handler+)          ; vector 32: TRAP #0
                        (m68k-reset cpu +org+ #x8000)
                        (let ((n (,(intern (format nil "~A-RUN" m) :isa.m68k) cpu 200)))
                          (host-write-string ,(format nil "~(~8A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " stop ")
                          (host-write-dec (m68k-stop cpu)))
                        (dotimes (r 8)
                          (show-reg "d" (aref (m68k-d cpu) r)))
                        (host-newline)
                        (host-write-string "        ")
                        (dotimes (r 8)
                          (show-reg "a" (aref (m68k-a cpu) r)))
                        (show-reg "sr" (m68k-sr cpu))
                        (show-reg "pc" (m68k-pc cpu))
                        (host-newline)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
