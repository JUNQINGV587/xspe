;; The GameCube DSP as a guest: a program assembled at compile time (gcdsp-assemble), run by the
;; interpreter (gcdsp-run) from IRAM: a dot product of two vectors in DRAM through MULXAC and its
;; extended opcode 'LD in a BLOOPI loop, a call, a shift, a store and HALT. Evaluated (gcdsp_prog:
;; ctil --eval, run.lisp calls main) and lowered to C (lower_gcdsp): both print the same.
(in-package :isa.gcdsp)

(defparameter *prog*
  (coerce (gcdsp-assemble
           '((m0) (clr :r 0) (clrp)
             (lri :d 0 :i #x000) (lri :d 3 :i #x400)
             (nx :x (ld :d 0 :r 0 :s 0))                      ; $ax0.l <- a[0], $ax1.l <- b[0]
             (bloopi :i 8 :a last)
             last (mulxac :s 0 :tt 0 :r 0 :x (ld :d 0 :r 0 :s 0)) ; $ac0 += product; product a[i]*b[i]
             (addp :d 0)                                       ; the last product
             (sr :s 30 :m #x100) (sr :s 28 :m #x101)
             (call :a twice) (call :a twice)
             (lsl16 :r 1)
             (halt)
             twice (inc :d 1) (ret))
           0)
          'vector))
(declaim (type (simple-array (unsigned-byte 16) (24)) *prog*))
(defvar *cpu* (make-gcdsp))
(declaim (type gcdsp *cpu*))

(defun show (name v digits)
  (declare (type (unsigned-byte 64) v) (type (unsigned-byte 8) digits))
  (host-write-string name)
  (host-write-string " ")
  (host-write-hex v digits)
  (host-newline))

(define-entry main "main" ()
  (let ((cpu *cpu*))
    (dotimes (i (length *prog*)) (setf (aref (gcdsp-iram cpu) i) (aref *prog* i)))
    (dotimes (i 8)
      (setf (aref (gcdsp-dram cpu) i) (+ i 1) (aref (gcdsp-dram cpu) (+ #x400 i)) (- 8 i)))
    (gcdsp-reset cpu)
    (let ((n (gcdsp-run cpu 1000)))
      (host-write-string "ran ")
      (host-write-dec n)
      (host-write-string " halt ")
      (host-write-dec (gcdsp-halt cpu))
      (host-write-string " refused ")
      (host-write-dec (gcdsp-refused cpu))
      (host-newline))
    (show "ac0" (aref (gcdsp-ac cpu) 0) 10)
    (show "ac1" (aref (gcdsp-ac cpu) 1) 10)
    (show "mem100" (aref (gcdsp-dram cpu) #x100) 4)
    (show "mem101" (aref (gcdsp-dram cpu) #x101) 4)
    (show "ar0" (aref (gcdsp-ar cpu) 0) 4)
    (show "ar3" (aref (gcdsp-ar cpu) 3) 4)
    (show "pc" (gcdsp-pc cpu) 4)
    0))
