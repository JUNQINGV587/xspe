;; a chain of 400 IFs as a value (a decoder's tree: DEFINE-DECODER) is
;; deeper than a C compiler nests ?: (clang: 256 brackets): ctil lowers it as
;; statements without nesting, and the value is the same
(in-package :core)
(defmacro chain (x n)
  (let ((form 9999))
    (loop for k from (1- n) downto 0
          do (setq form `(if (= (logand ,x #xFFFF) ,(* 3 k)) ,(+ k 1000) ,form)))
    form))
(defparameter *in* (make-array 4 :element-type '(unsigned-byte 32) :initial-contents '(0 300 1197 7)))
(declaim (type (simple-array (unsigned-byte 32) (4)) *in*))
(defun f (x)
  (declare (type (unsigned-byte 32) x))
  (chain x 400))
(define-entry main "main" ()
  (dotimes (i 4) (host-write-udec (f (aref *in* i))) (host-write-string " "))
  (host-newline)
  nil)
#-ctil (main)
