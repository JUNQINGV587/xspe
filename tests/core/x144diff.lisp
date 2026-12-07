;; The IEEE primitives on :ext144, the x87's layout with a 128-bit significand, and its rounding to the
;; x87's double extended format in its three precisions (:ext80, :ext80/p53, :ext80/p24), against GNU
;; MPFR: the random cases x144diff.c generated (loaded before this file as x144cases.lisp), each
;; primitive's result and its fflags (tininess after rounding) compared. core_x144diff evaluates the
;; reference (ctil --eval); lower_x144diff runs it as C, where the format's values and intermediates are
;; of the 256-bit class. Prints the cases per operation and the differences, if any.
(in-package :core)

(defvar *x144-seen* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0))
(declaim (type (simple-array (unsigned-byte 32) (16)) *x144-seen*))

;; one operation: its result (WHAT 0) or its flags; the mode RM is a value (the reference takes it at run
;; time). A result is a value of the format, or of :ext80 in the conversion to it
(defmacro x144-both (op &rest args)
  `(if (= what 0) (,op ,@args) (fflags ,op ,@args)))

(defun x144-op (op prec rm a b what)
  (declare (type (unsigned-byte 144) a b) (type u8 op) (type u2 prec) (type u3 rm what))
  (case op
    (0 (x144-both fadd :ext144 rm a b))
    (1 (x144-both fsub :ext144 rm a b))
    (2 (x144-both fmul :ext144 rm a b))
    (3 (x144-both fdiv :ext144 rm a b))
    (4 (x144-both fsqrt :ext144 rm a))
    (5 (x144-both frem :ext144 a b))
    (6 (x144-both fround-int :ext144 rm a))
    ;; an :ext80 operand: its sign and exponent in the high word, its 64 bits in the low one
    (7 (let ((x (logior (ash (wrap 16 (ash a -128)) 64) (wrap 64 a)))) (x144-both fcvt :ext144 :ext80 rm x)))
    (8 (case prec
         (0 (x144-both fcvt :ext80 :ext144 rm a))
         (1 (x144-both fcvt :ext80/p53 :ext144 rm a))
         (t (x144-both fcvt :ext80/p24 :ext144 rm a))))
    (9 (let ((i (sext 64 (wrap 64 a)))) (x144-both int-to-f :ext144 rm i)))
    (10 (if (= what 0)
            (wrap 32 (fcvt-to-int :ext144 rm a -2147483648 2147483647))
            (fflags fcvt-to-int :ext144 rm a -2147483648 2147483647)))
    (t (x144-both flt :ext144 a b))))

(defun x144-show (c what got want)
  (host-write-string "case ")
  (host-write-dec c)
  (host-write-string (if (= what 0) " result " " flags "))
  (host-write-hex (wrap 16 (ash got -128)) 4)
  (host-write-string ":")
  (host-write-hex (wrap 64 (ash got -64)) 16)
  (host-write-hex (wrap 64 got) 16)
  (host-write-string ", MPFR ")
  (host-write-hex (wrap 16 (ash want -128)) 4)
  (host-write-string ":")
  (host-write-hex (wrap 64 (ash want -64)) 16)
  (host-write-hex (wrap 64 want) 16)
  (host-newline))

(defun x144-word3 (i)
  "the value of the three case words from I: sign and exponent, the high and the low 64 bits"
  (declare (type u32 i))
  (the (unsigned-byte 144) (logior (ash (wrap 16 (aref *x144-cases* i)) 128)
                                   (ash (aref *x144-cases* (+ i 1)) 64) (aref *x144-cases* (+ i 2)))))

(define-entry main "main" ()
  (let ((bad 0) (shown 0))
    (dotimes (c +x144-ncases+)
      (let* ((base (* c 13))
             (op (aref *x144-cases* base)) (prec (aref *x144-cases* (+ base 1)))
             (rm (aref *x144-cases* (+ base 2)))
             (a (x144-word3 (+ base 3))) (b (x144-word3 (+ base 6)))
             (wantv (x144-word3 (+ base 9)))
             ;; an :ext80 result: its sign and exponent above its 64 bits
             (want (if (= op 8) (logior (ash (wrap 16 (ash wantv -128)) 64) (wrap 64 wantv)) wantv))
             (wantf (aref *x144-cases* (+ base 12)))
             (r (x144-op op prec rm a b 0))
             (diff 0))
        (setf (aref *x144-seen* op) (+ (aref *x144-seen* op) 1))
        (unless (= r want)
          (setq diff 1)
          (when (< shown 20) (setq shown (+ shown 1)) (x144-show c 0 r want)))
        (let ((f (x144-op op prec rm a b 1)))
          (unless (= f wantf)
            (setq diff 1)
            (when (< shown 20) (setq shown (+ shown 1)) (x144-show c 1 f wantf))))
        (setq bad (+ bad diff))))
    (host-write-string "cases per operation:")
    (dotimes (op 12)
      (host-write-string " ")
      (host-write-dec (aref *x144-seen* op)))
    (host-newline)
    (host-write-dec +x144-ncases+)
    (host-write-string " cases, ")
    (host-write-dec bad)
    (host-write-string " differ")
    (host-newline)))

#-ctil (main)
