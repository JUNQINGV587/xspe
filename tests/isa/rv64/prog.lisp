;; RV64 as a guest: a program assembled at compile time from the DEFRV
;; encodings, run by the interpreter (rv64-run). The same file is evaluated
;; (rv64_prog: ctil --eval, with run.lisp calling main) and lowered to C
;; (lower_rv64): both must print the same.
(in-package :isa.rv64)

(defconstant +org+ #x10000)
(defparameter *prog*
  (coerce (rv64-assemble
           '((addi 1 0 10) (addi 2 0 0)
             top (add 2 2 1) (addi 1 1 -1) (bne 1 0 top)        ; x2 = 55
             (addi 3 0 2000) (sd 2 8 3) (ld 4 8 3)               ; x4 = x2 through memory
             (addi 5 0 -1) (addi 7 0 68) (sll 6 5 7)             ; x6 = -1 << (68 mod 64)
             (sub 8 4 5) (and 9 6 4) (or 10 9 7) (xor 11 10 5)   ; 56, 48, 116, ~116
             (add 0 4 4) (add 12 0 0))                           ; x0 stays 0
           +org+)
          'vector))
(declaim (type (simple-array (unsigned-byte 32) (17)) *prog*))
(defvar *cpu* (make-rv64))
(declaim (type rv64 *cpu*))

(defun show (r)
  (declare (type (unsigned-byte 8) r))
  (host-write-string "x")
  (host-write-dec r)
  (host-write-string " ")
  (host-write-hex (aref (rv64-x *cpu*) r) 16)
  (host-newline))

(define-entry main "main" ()
  (let ((cpu *cpu*))
    (dotimes (i (length *prog*))
      (rv-store 32 (+ +org+ (* 4 i)) (aref *prog* i)))
    (setf (rv64-pc cpu) +org+)
    (let ((n (rv64-run cpu (+ +org+ (* 4 (length *prog*))) 1000)))
      (host-write-string "ran ")
      (host-write-dec n)
      (host-write-string " exc ")
      (host-write-dec (rv64-exc cpu))
      (host-newline))
    (dotimes (r 13) (show r))
    ;; little-endian: the low byte of x2 first
    (host-write-string "bytes at 2008 ")
    (dotimes (i 8)
      (host-write-hex (mem-read 8 (+ 2008 i)) 2))
    (host-newline)))

#-ctil (main)
