;;;; vfpufn.lisp - the VFPU's functions against a console's results: pspautotests' cpu/vfpu/exact.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; *vfpu-exact* (pspauto.c writes it from the pinned exact.expected, [PSPAUTOTESTS]: the suite states no
;;;; licence, so its file stays outside the tree) holds each input and what a PSP printed for vrcp vrsq
;;;; vsqrt vsin vcos vnsin vasin vexp2 vrexp2 vlog2 vnrcp of it. The functions run here as vfpu.lisp
;;;; describes them over gen/vfputab.lisp's coefficients; no console has run this file.

(in-package :isa.mips)

(let ((wrong 0) (names '(vfpu-rcp vfpu-rsqrt vfpu-sqrt vfpu-sin vfpu-cos nsin vfpu-asin vfpu-exp2 rexp2 vfpu-log2 nrcp)))
  (dolist (row *vfpu-exact*)
    (let ((x (first row)))
      (loop for want in (rest row) for name in names
            for got = (case name
                        (nsin (logxor (vfpu-sin x) #x80000000))
                        (rexp2 (vfpu-exp2 (logxor x #x80000000)))
                        (nrcp (logxor (vfpu-rcp x) #x80000000))
                        (vfpu-rcp (vfpu-rcp x)) (vfpu-rsqrt (vfpu-rsqrt x)) (vfpu-sqrt (vfpu-sqrt x))
                        (vfpu-sin (vfpu-sin x)) (vfpu-cos (vfpu-cos x)) (vfpu-asin (vfpu-asin x))
                        (vfpu-exp2 (vfpu-exp2 x)) (t (vfpu-log2 x)))
            do (unless (= got want)
                 (incf wrong)
                 (format t "~8,'0X ~(~A~): ~8,'0X  WRONG, want ~8,'0X~%" x name got want)))))
  (format t "~D inputs, 11 functions each~%" (length *vfpu-exact*))
  (format t "~:[FAIL~;PASS~] (~D wrong)~%" (= wrong 0) wrong))
