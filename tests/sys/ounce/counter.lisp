;; The Switch 2's system counter (src/isa/a64/sys.lisp, the build model's :a64-cntfrq, ouncebuild.lisp):
;; CNTFRQ_EL0 reads 31.25 MHz, the rate of nn::os::GetSystemTickFrequency's constant 31,250,000
;; ([SCARLETNX] docs/platforms/nx/ounce.md, src/nx/runtime/clock.c), and CNTVCT_EL0 then CNTPCT_EL0 go
;; forward. The words are llvm-mc's (LLVM 23.1.5, --triple=aarch64 -show-encoding), as tests/isa/a64/sys.lisp's.
;; The same file is evaluated (ounce_counter, with tests/isa/a64/run.lisp calling main: the reference's
;; counter, one a read) and lowered to C (lower_ounce_counter: the unix resolute's host_a64_counter, given
;; the build's frequency): both must print the same.
(in-package :isa.a64)

(defconstant +org+ #x10000)
(defparameter *prog*
  (coerce
   (list #xD53BE005    ; mrs x5, cntfrq_el0
         #xD53BE044    ; mrs x4, cntvct_el0
         #xD53BE021)   ; mrs x1, cntpct_el0
   'vector))
(declaim (type (simple-array (unsigned-byte 32) (3)) *prog*))
(defvar *cpu* (make-a64))
(declaim (type a64 *cpu*))

(define-entry main "main" ()
  (let ((cpu *cpu*))
    (host-wmem-reserve 39)
    (dotimes (i (length *prog*))
      (with-isa (a64) (set-mem 32 (+ +org+ (* 4 i)) (aref *prog* i))))
    (setf (a64-pc cpu) +org+)
    (let ((n (a64-run cpu (+ +org+ (* 4 (length *prog*))) 10)))
      (host-write-string "ran ")
      (host-write-dec n)
      (host-write-string " exc ")
      (host-write-dec (a64-exc cpu))
      (host-newline))
    (host-write-string "mrs x5, cntfrq_el0: ")
    (host-write-udec (aref (a64-x cpu) 5))
    (host-write-string (if (= (aref (a64-x cpu) 5) 31250000) "" "  WRONG, want 31250000"))
    (host-newline)
    (host-write-string "cntvct_el0 then cntpct_el0 go forward: ")
    (host-write-string (if (>= (aref (a64-x cpu) 1) (aref (a64-x cpu) 4)) "yes" "no"))
    (host-newline)))

#-ctil (main)
