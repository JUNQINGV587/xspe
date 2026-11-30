;; a dotimes byte loop: the loop variable as part of a byte position
(in-package :core)
(defun put (v n) (declare (type u64 v) (type u8 n))
  (let ((s 0)) (declare (type u64 s)) (dotimes (i n) (setq s (logior s (ldb (byte 8 (* 8 i)) v)))) s))
(define-entry main "lps3_main" () (host-write-hex (put #x1234 2) 4) (host-newline))
#-ctil (main)
