;; a recursive call whose result a LET binds: its type is known only after a
;; first pass over the function (ctil lowers it again until the types settle)
(in-package :core)
(declaim (type (unsigned-byte 32) *count*))
(defvar *count* 0)
(defun counted (kind bits)
  (declare (type (unsigned-byte 8) kind) (type (unsigned-byte 32) bits))
  (case kind
    (0 (setq *count* (wrap 32 (+ *count* bits))) *count*)
    (otherwise (let ((c (counted (- kind 1) bits))) (wrap 32 (+ c 1))))))
(define-entry main "main" ()
  (host-write-udec (counted 3 5)) (host-write-string " ")
  (host-write-udec (counted 0 7)) (host-newline))
#-ctil (main)
