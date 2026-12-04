;; a chain of 400 IFs as a value (a decoder's tree: DEFINE-DECODER) is
;; deeper than a C compiler nests ?: (clang: 256 brackets): ctil lowers it as
;; statements without nesting, and the value is the same. The same chain
;; with a statement in each branch (an executor's tree, whose blocks nest
;; past 256 brackets too: G) is flat as well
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
(declaim (type (unsigned-byte 32) *out*))
(defvar *out* 0)
(defmacro chain-stmt (x n)
  (let ((form '(setq *out* 9999)))
    (loop for k from (1- n) downto 0
          do (setq form `(if (= (logand ,x #xFFFF) ,(* 3 k))
                             (progn (setq *out* (+ *out* 1)) (setq *out* (+ *out* ,(+ k 1000))))
                             ,form)))
    form))
(defun g (x)
  (declare (type (unsigned-byte 32) x))
  (setq *out* 0)
  (chain-stmt x 400)
  nil)
(define-entry main "main" ()
  (dotimes (i 4) (host-write-udec (f (aref *in* i))) (host-write-string " "))
  (host-newline)
  (dotimes (i 4) (g (aref *in* i)) (host-write-udec *out*) (host-write-string " "))
  (host-newline)
  nil)
#-ctil (main)
