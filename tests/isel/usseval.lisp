;;;; usseval.lisp - usselow.lisp's modules written to *USSEVAL-DIR* for spirv-val (isel_ussespv_val).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isel)

(defun low-save (name n)
  (with-open-file (f (format nil "~A/~A.spv" *usseval-dir* name) :direction :output :element-type '(unsigned-byte 8)
                                                                  :if-exists :supersede)
    (dotimes (i n) (let ((w (aref (ux-words *low-x*) i))) (dotimes (b 4) (write-byte (ldb (byte 8 (* 8 b)) w) f))))))
(main)
