;; The elementary functions on :ext144 (src/core/fwide.lisp) against GNU MPFR: the cases fwidediff.c made
;; (loaded before this file as fwidecases.lisp), each result's distance from MPFR's value rounded to 128
;; bits, in units of the last of those bits. Prints the largest distance of each function and the cases
;; past 128 units (2^-120 of the value: the bound fwide.lisp gives). core_fwidediff evaluates them;
;; lower_fwidediff runs them as C.
(in-package :core)

(defvar *fw-max* (make-array 8 :element-type '(unsigned-byte 32) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 32) (8)) *fw-max*))

(defun fw-op (op x y)
  (declare (type u8 op) (type wide x y))
  (case op
    (0 (wide-sin x))
    (1 (wide-cos x))
    (2 (wide-tan x))
    (3 (wide-cot x))
    (4 (wide-atan2 y x))
    (5 (wide-exp2m1 x))
    (6 (wide-log2 x))
    (t (wide-log2p1 x))))

(defun fw-ordinal (x)
  "the magnitude of the canonical :ext144 X as an integer in its order"
  (declare (type wide x))
  (logior (ash (wrap 256 (bit-field x 128 15)) 127) (bit-field x 0 127)))

(defun fw-word3 (i)
  (declare (type u32 i))
  (the (unsigned-byte 144) (logior (ash (wrap 16 (aref *fw-cases* i)) 128)
                                   (ash (aref *fw-cases* (+ i 1)) 64) (aref *fw-cases* (+ i 2)))))

(define-entry main "main" ()
  (let ((past 0))
    (dotimes (c +fw-ncases+)
      (let* ((base (* c 10)) (op (aref *fw-cases* base))
             (x (fw-word3 (+ base 1))) (y (fw-word3 (+ base 4))) (want (fw-word3 (+ base 7)))
             (got (fw-op op x y))
             ;; the distance in units of the 128th bit; another sign, or past 2^32 units, as 2^32 - 1
             (d (if (/= (fsign :ext144 got) (fsign :ext144 want))
                    #xFFFFFFFF
                    (min #xFFFFFFFF (abs (- (fw-ordinal got) (fw-ordinal want)))))))
        (when (> d (aref *fw-max* op)) (setf (aref *fw-max* op) d))
        (when (> d 128)
          (setq past (+ past 1))
          (when (<= past 10)
            (host-write-string "case ")
            (host-write-dec c)
            (host-write-string ": ")
            (host-write-dec d)
            (host-write-string " units")
            (host-newline)))))
    (host-write-string "largest distance (sin cos tan cot atan2 exp2m1 log2 log2p1):")
    (dotimes (op 8)
      (host-write-string " ")
      (host-write-dec (aref *fw-max* op)))
    (host-newline)
    (host-write-dec +fw-ncases+)
    (host-write-string " cases, ")
    (host-write-dec past)
    (host-write-string " past 128 units")
    (host-newline)))

#-ctil (main)
