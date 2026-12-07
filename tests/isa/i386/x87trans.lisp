;;;; x87trans.lisp - the x87's transcendental results (src/isa/x86/x87.lisp) against GNU MPFR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The cases x87trans.c made with MPFR (x87tcases.lisp, loaded before this
;;;; file): each instruction's value function on finite operands under an FCW,
;;;; its result and its flags (IE DE ZE OE UE PE and C1) compared with the
;;;; correctly rounded result of the x87's own reduction. i386_x87trans
;;;; evaluates them; lower_i386_x87trans runs them as C, where :ext144's values
;;;; are of the 256-bit class. Prints the cases per instruction and the
;;;; differences (at most 20).

(in-package :isa.i386)

(defvar *x87t-seen* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 32) (8)) *x87t-seen*))

(defun x87t-op (op fcw y x)
  "the result of the instruction OP (x87trans.c's numbers) on ST(1) Y and ST(0) X"
  (declare (type u8 op) (type u16 fcw) (type (unsigned-byte 80) y x))
  (case op
    (0 (x87-trig 0 fcw x))
    (1 (x87-trig 1 fcw x))
    (2 (x87-trig 2 fcw x))
    (3 (x87-atan fcw y x))
    (4 (x87-exp2m1 fcw x))
    (5 (x87-log2 fcw y x))
    (t (x87-log2p1 fcw y x))))

(defun x87t-word2 (i)
  "the 80-bit value of the case words from I: the sign and exponent, the 64 bits"
  (declare (type u32 i))
  (logior (ash (wrap 16 (aref *x87t-cases* i)) 64) (aref *x87t-cases* (+ i 1))))

(defun x87t-show (c got gotf want wantf)
  (host-write-string "case ")
  (host-write-dec c)
  (host-write-string " ")
  (host-write-hex (wrap 16 (ash got -64)) 4)
  (host-write-string ":")
  (host-write-hex (wrap 64 got) 16)
  (host-write-string " flags ")
  (host-write-hex gotf 4)
  (host-write-string ", MPFR ")
  (host-write-hex (wrap 16 (ash want -64)) 4)
  (host-write-string ":")
  (host-write-hex (wrap 64 want) 16)
  (host-write-string " flags ")
  (host-write-hex wantf 4)
  (host-newline))

(define-entry main "main" ()
  (let ((bad 0) (shown 0))
    (dotimes (c +x87t-ncases+)
      (let* ((base (* c 9))
             (op (aref *x87t-cases* base)) (fcw (aref *x87t-cases* (+ base 1)))
             (y (x87t-word2 (+ base 2))) (x (x87t-word2 (+ base 4))) (want (x87t-word2 (+ base 6)))
             (wantf (aref *x87t-cases* (+ base 8)))
             (r (x87t-op op fcw y x))
             (got (x87-val r)) (gotf (logand (x87-flags r) #x23F)))
        (setf (aref *x87t-seen* op) (+ (aref *x87t-seen* op) 1))
        (unless (and (= got want) (= gotf wantf))
          (setq bad (+ bad 1))
          (when (< shown 20) (setq shown (+ shown 1)) (x87t-show c got gotf want wantf)))))
    (host-write-string "cases per instruction:")
    (dotimes (op 7)
      (host-write-string " ")
      (host-write-dec (aref *x87t-seen* op)))
    (host-newline)
    (host-write-dec +x87t-ncases+)
    (host-write-string " cases, ")
    (host-write-dec bad)
    (host-write-string " differ")
    (host-newline)))

#-ctil (main)
