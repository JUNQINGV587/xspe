;; lowering: (ldb (byte s p) x) with 64 < s <= 256 and p + s > 256, a field wider than 64 bits that reaches past
;; the widest class, of unsigned and signed operands, alone and inside modular contexts (a sum under WRAP, a wider
;; WRAP, THE), against the same field computed by ctil's evaluator while this program is lowered (wideldb-tables).
;; Such a field sent ctil round lw_prim, lw_modw and lw until its stack overflowed (#763)
(in-package :core)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *wideldb-operands*
    (list 0 1 (1- (ash 1 256)) (ash 1 255) (1- (ash 1 255)) (ash 1 200) (1- (ash 1 200))
          #x0123456789ABCDEF0011223344556677FEDCBA98765432108899AABBCCDDEEFF
          #xF0E1D2C3B4A5968778695A4B3C2D1E0F00112233445566778899AABBCCDDEEFF
          #x8000000000000000FFFFFFFFFFFFFFFF00000000000000007FFFFFFFFFFFFFFF))
  ;; (name form): a function of the 256-bit operand X
  (defparameter *wideldb-cases*
    '((wideldb-u128 (ldb (byte 128 200) x))
      (wideldb-u200 (ldb (byte 200 100) x))
      (wideldb-u256 (ldb (byte 256 1) x))
      (wideldb-s128 (ldb (byte 128 200) (sext 256 x)))
      (wideldb-s200 (ldb (byte 200 100) (sext 256 x)))
      (wideldb-above (ldb (byte 100 300) x))
      (wideldb-sabove (ldb (byte 100 300) (sext 256 x)))
      (wideldb-s64 (ldb (byte 96 220) (sext 64 (ldb (byte 64 0) x))))
      (wideldb-wrap (wrap 128 (+ (ldb (byte 128 200) (sext 256 x)) 1)))
      (wideldb-wrap200 (wrap 200 (ldb (byte 128 200) (sext 256 x))))
      (wideldb-the (the (unsigned-byte 200) (ldb (byte 200 100) x))))))

(defmacro wideldb-functions ()
  `(progn
     ,@(loop for (name form) in *wideldb-cases*
             collect `(defun ,name (x) (declare (type (unsigned-byte 256) x)) ,form))))

(wideldb-functions)

(defmacro wideldb-tables ()
  "the operands and each case's field of each, as the evaluator computes it, in 128-bit halves; WIDELDB-RUN and
WIDELDB-NAME, the k-th case's function and name"
  (let* ((ops *wideldb-operands*) (n (length ops)) (names (mapcar #'first *wideldb-cases*))
         (want (loop for nm in names append (loop for x in ops collect (funcall nm x)))))
    (flet ((halves (vs part) (mapcar (lambda (v) (ldb (byte 128 (* 128 part)) v)) vs)))
      `(progn
         (declaim (type (simple-array (unsigned-byte 128) (,n)) *wideldb-x-lo* *wideldb-x-hi*)
                  (type (simple-array (unsigned-byte 128) (,(length want))) *wideldb-want-lo* *wideldb-want-hi*))
         (defparameter *wideldb-x-lo* (make-array ,n :element-type '(unsigned-byte 128) :initial-contents ',(halves ops 0)))
         (defparameter *wideldb-x-hi* (make-array ,n :element-type '(unsigned-byte 128) :initial-contents ',(halves ops 1)))
         (defparameter *wideldb-want-lo* (make-array ,(length want) :element-type '(unsigned-byte 128)
                                                                    :initial-contents ',(halves want 0)))
         (defparameter *wideldb-want-hi* (make-array ,(length want) :element-type '(unsigned-byte 128)
                                                                    :initial-contents ',(halves want 1)))
         (defconstant +wideldb-n+ ,n)
         (defconstant +wideldb-cases+ ,(length names))
         (defun wideldb-run (k x)
           (declare (type (unsigned-byte 8) k) (type (unsigned-byte 256) x))
           (case k ,@(loop for nm in names for k from 0 collect `(,k (,nm x))) (t 0)))
         (defun wideldb-name (k)
           (declare (type (unsigned-byte 8) k))
           (case k ,@(loop for nm in names for k from 0 collect `(,k (host-write-string ,(string-downcase (symbol-name nm))))))
           nil)))))

(wideldb-tables)

(defun wideldb-join (lo hi)
  "the 256-bit value of two 128-bit halves (modular: an exact shift of a 128-bit value by 128 is checked)"
  (declare (type (unsigned-byte 128) lo hi))
  (wrap 256 (logior lo (ash hi 128))))

(defun wideldb-hex (v)
  (declare (type (unsigned-byte 256) v))
  (dotimes (i 4)
    (host-write-hex (ldb (byte 64 (* 64 (- 3 i))) v) 16)))

(define-entry main "main" ()
  (dotimes (k +wideldb-cases+)
    (let ((ok 0) (bad 0))
      (declare (type (unsigned-byte 32) ok bad))
      (dotimes (i +wideldb-n+)
        (let* ((x (wideldb-join (aref *wideldb-x-lo* i) (aref *wideldb-x-hi* i)))
               (j (+ (* k +wideldb-n+) i))
               (want (wideldb-join (aref *wideldb-want-lo* j) (aref *wideldb-want-hi* j)))
               (got (wideldb-run k x)))
          (declare (type (unsigned-byte 256) x want got))
          (if (= got want)
              (setq ok (+ ok 1))
              (progn
                (setq bad (+ bad 1))
                (host-write-string "  ") (wideldb-name k) (host-write-string " x ") (wideldb-hex x)
                (host-write-string " got ") (wideldb-hex got) (host-write-string " want ") (wideldb-hex want)
                (host-newline)))))
      (wideldb-name k) (host-write-string ": ") (host-write-udec ok) (host-write-string " of ")
      (host-write-udec (+ ok bad)) (host-write-string " as the evaluator") (host-newline)))
  nil)
#-ctil (main)
