;; an IF whose test is an AND (a conditional in C) under WRAP of 256 bits, a branch of the 256-bit class:
;; the test of the modular IF keeps its parentheses (the AND's ?: in the test of the IF's ?: read as one
;; chain, and C refused the types of its arms)
(in-package :core)
(defun wideand-f (a b e)
  (declare (type (unsigned-byte 1) a b) (type (signed-byte 96) e))
  (ash (wrap 256 (if (and (= a 1) (not (logbitp 0 b))) 0 (+ e 16383))) 128))
(define-entry main "main" ()
  (dotimes (k 4)
    (host-write-udec (wrap 64 (ash (wideand-f (ldb (byte 1 0) k) (ldb (byte 1 1) k) 5) -128)))
    (host-write-string " "))
  (host-newline)
  nil)
#-ctil (main)
