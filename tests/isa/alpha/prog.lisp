;;;; prog.lisp - an Alpha program, assembled by alpha-assemble, run by every model (evaluated and lowered to C).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The program, base architecture only: a loop (R1 = 10 + 9 + ... + 1 =
;;;; 55); a subroutine call through BSR and RET (R5 = 55 * 4 + 1 = 221, by
;;;; S4ADDQ); an unaligned longword store and load with the handbook's
;;;; LDQ_U/INSxL/MSKxL/STQ_U and LDQ_U/EXTxL/EXTxH sequences (R7 =
;;;; #x12345678, stored at #x3003); LDQ_L/STQ_C (R9 = 1); T floating point
;;;; (R10 = (55.0 * 1.5) chopped to an integer = 82, by CVTQT, MULT,
;;;; CVTTQ/C); G floating point (R11 = 7 * 3 = 21 through CVTQG, MULG,
;;;; CVTGQ); then CALL_PAL HALT, which leaves its exception pending. Every
;;;; model gives the same registers.

(in-package :isa.alpha)

(defconstant +org+ #x1000)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *prog-forms*
    '((addq.i 31 10 2) (or 31 31 1)
      top (addq 1 2 1) (subq.i 2 1 2) (bne 2 top)
      (bsr 26 sub)
      ;; the unaligned store of R6 at R3 = #x3003
      (lda 3 31 #x3003) (ldah 6 31 #x1234) (lda 6 6 #x5678)
      (ldq_u 12 3 0) (ldq_u 13 3 3)
      (insll 6 3 14) (inslh 6 3 15) (mskll 12 3 12) (msklh 13 3 13)
      (or 12 14 12) (or 13 15 13) (stq_u 13 3 3) (stq_u 12 3 0)
      ;; and its load into R7
      (ldq_u 12 3 0) (ldq_u 13 3 3) (extll 12 3 12) (extlh 13 3 13) (or 12 13 7)
      (addl 7 31 7)
      ;; LDQ_L/STQ_C
      (lda 4 31 #x3100) (ldq_l 8 4 0) (addq.i 8 1 8) (or 8 31 9) (stq_c 9 4 0)
      ;; T: 55 * 1.5 chopped
      (stq 1 4 8) (ldt 1 4 8) (cvtqt 31 1 1) (lda 8 31 3) (stq 8 4 16) (ldt 2 4 16) (cvtqt 31 2 2)
      (lda 8 31 2) (stq 8 4 24) (ldt 3 4 24) (cvtqt 31 3 3) (divt 2 3 2) (mult 1 2 1)
      (cvttq/c 31 1 1) (stt 1 4 32) (ldq 10 4 32)
      ;; G: 7 * 3
      (lda 8 31 7) (stq 8 4 40) (ldt 4 4 40) (cvtqg 31 4 4) (lda 8 31 3) (stq 8 4 48) (ldt 5 4 48)
      (cvtqg 31 5 5) (mulg 4 5 4) (cvtgq 31 4 4) (stt 4 4 56) (ldq 11 4 56)
      (call_pal 0)
      sub (s4addq 1 31 5) (addq.i 5 1 5) (ret 31 26 1)))
  (defparameter *init* '((#x3000 . #x1111111111111111) (#x3008 . #x2222222222222222))))

(defun show-reg (name v)
  (declare (type (unsigned-byte 64) v))
  (host-write-string " ")
  (host-write-string name)
  (host-write-string "=")
  (host-write-hex v 16))

(defmacro define-cpus ()
  `(progn
     ,@(loop for m in (alpha-models)
             for v = (intern (format nil "*CPU-~A*" m) :isa.alpha)
             collect `(defvar ,v (make-alpha))
             collect `(declaim (type alpha ,v)))))
(define-cpus)

;; the words of FORMS for model M stored from AT, little-endian
(defmacro store-words (m forms at)
  (let ((ws (alpha-assemble m forms at)))
    `(progn ,@(loop for w in ws for a from at by 4
                    collect `(mem-write 32 ,a ,w :le)))))

(defmacro run-models ()
  `(progn
     ,@(loop for m in (alpha-models)
             collect `(let ((cpu ,(intern (format nil "*CPU-~A*" m) :isa.alpha)))
                        (store-words ,m ,*prog-forms* ,+org+)
                        ,@(loop for (a . v) in *init* collect `(mem-write 64 ,a ,v :le))
                        (,(alpha-sym m 'start) cpu +org+)
                        (let ((n (,(alpha-sym m 'run) cpu 1000)))
                          (host-write-string ,(format nil "~(~5A~) ran " m))
                          (host-write-dec n)
                          (host-write-string " exc ")
                          (host-write-dec (alpha-exc cpu))
                          (host-write-string " palfn ")
                          (host-write-dec (alpha-palfn cpu)))
                        (host-newline)
                        (dolist-regs (r (1 5 7 9 10 11))
                          (show-reg "r" (aref (alpha-r cpu) r)))
                        (host-newline)
                        (host-write-string "      ")
                        (show-reg "pc" (alpha-pc cpu))
                        (show-reg "mem3000" (mem-read 64 #x3000 :le))
                        (show-reg "mem3008" (mem-read 64 #x3008 :le))
                        (host-newline)))))

;; the forms of BODY for each R of the constant list REGS
(defmacro dolist-regs ((r regs) &body body)
  `(progn ,@(loop for k in regs collect `(let ((,r ,k)) ,@body))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
