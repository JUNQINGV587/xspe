;;;; x87edge.lisp - the x87's transcendental instructions where their pages are silent, as an Intel core does them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each case is what an Intel Core i3-7020U's x87 gave ([X87HOST]), RC to
;;;; nearest, every exception masked: the operands out of F2XM1's and
;;;; FYL2XP1's ranges (their results "undefined"), the infinities there, the
;;;; inexact flag on an exact result, and two FSIN operands whose 66-bit-Pi
;;;; reduction moves the result 1785 and 5984 units in the last place from the
;;;; sine with the true pi. i386_x87diff never draws these operands (an AMD core
;;;; may differ), so they are checked here against the value functions of
;;;; src/isa/x86/x87.lisp. Each line: the instruction, ST(1) and ST(0), the
;;;; result and the flags compared (IE DE ZE OE UE PE, C1 where MASK says, C2).

(in-package :isa.i386)

(defparameter *x87-edge-cases*
  ;; (name y x result flags mask)
  '(("f2xm1 1.5" 0 #x3FFFC000000000000000 #x3FFFC000000000000000 #x20 #x63F)
    ("f2xm1 -2" 0 #xC0008000000000000000 #xC0008000000000000000 #x20 #x63F)
    ("f2xm1 20000" 0 #x400D9C40000000000000 #x400D9C40000000000000 #x20 #x63F)
    ("f2xm1 +inf" 0 #x7FFF8000000000000000 #x7FFF8000000000000000 0 #x63F)
    ("f2xm1 -inf" 0 #xFFFF8000000000000000 #xBFFF8000000000000000 0 #x63F)
    ("f2xm1 1" 0 #x3FFF8000000000000000 #x3FFF8000000000000000 #x20 #x63F)
    ("f2xm1 -1" 0 #xBFFF8000000000000000 #xBFFE8000000000000000 #x20 #x63F)
    ("fyl2xp1 2 -3" #x40008000000000000000 #xC000C000000000000000 #xC000C000000000000000 #x20 #x63F)
    ("fyl2xp1 2 -1" #x40008000000000000000 #xBFFF8000000000000000 #xBFFF8000000000000000 #x20 #x63F)
    ("fyl2xp1 2 -inf" #x40008000000000000000 #xFFFF8000000000000000 #xFFFFC000000000000000 1 #x63F)
    ("fyl2xp1 2 +inf" #x40008000000000000000 #x7FFF8000000000000000 #x7FFF8000000000000000 0 #x63F)
    ("fyl2xp1 -3 +inf" #xC000C000000000000000 #x7FFF8000000000000000 #xFFFF8000000000000000 0 #x63F)
    ("fyl2xp1 2 3" #x40008000000000000000 #x4000C000000000000000 #x40018000000000000000 #x20 #x63F)
    ("fyl2xp1 2 -0.99" #x40008000000000000000 #xBFFEFD70A3D70A3D70A4 #xC002D49A784BCD1B8B01 #x20 #x43F)
    ("fyl2x 1 8" #x3FFF8000000000000000 #x40028000000000000000 #x4000C000000000000000 #x20 #x63F)
    ("fyl2x 3 1" #x4000C000000000000000 #x3FFF8000000000000000 0 0 #x63F)
    ("fyl2x 0 8" 0 #x40028000000000000000 0 0 #x63F)
    ("fpatan 1 0" #x3FFF8000000000000000 0 #x3FFFC90FDAA22168C235 #x220 #x63F)
    ("fpatan -0 -1" #x80000000000000000000 #xBFFF8000000000000000 #xC000C90FDAA22168C235 #x220 #x63F)
    ("fpatan 0 1" 0 #x3FFF8000000000000000 0 0 #x63F)
    ("fsin -58949.27" 0 #xC00FE64548CA270FE656 #xBFFEC53CFC8A014D47A7 #x20 #x43F)
    ("fsin -234259.8" 0 #xC011E4D3D10FE4B6159E #xBFFEC44E2DFA1A1BFEFA #x20 #x43F)
    ("fsin 2^63" 0 #x403E8000000000000000 #x403E8000000000000000 #x400 #x63F)
    ("fsin 2^63-1" 0 #x403DFFFFFFFFFFFFFFFF #x3FFEE0AB9300DA6D2684 #x20 #x43F)
    ("fcos -0" 0 #x80000000000000000000 #x3FFF8000000000000000 0 #x63F)
    ("fptan -0" 0 #x80000000000000000000 #x80000000000000000000 0 #x63F)))

(defun x87-edge-op (name y x)
  (let ((fcw #x37F)
        (op (subseq name 0 (position #\Space name))))
    (cond ((string= op "f2xm1") (x87-exp2m1 fcw x))
          ((string= op "fyl2xp1") (x87-log2p1 fcw y x))
          ((string= op "fyl2x") (x87-log2 fcw y x))
          ((string= op "fpatan") (x87-atan fcw y x))
          ((string= op "fsin") (x87-trig 0 fcw x))
          ((string= op "fcos") (x87-trig 1 fcw x))
          (t (x87-trig 2 fcw x)))))

(let ((bad 0))
  (dolist (c *x87-edge-cases*)
    (destructuring-bind (name y x want wantf mask) c
      (let* ((r (x87-edge-op name y x)) (got (x87-val r)) (gotf (logand (x87-flags r) mask)))
        (if (and (= got want) (= gotf (logand wantf mask)))
            (format t "~A: ~20,'0X~%" name got)
            (progn (incf bad)
                   (format t "~A: ~20,'0X flags ~X, the Intel core's ~20,'0X flags ~X~%" name got gotf want wantf))))))
  (format t "~D cases, ~D differ~%" (length *x87-edge-cases*) bad))
