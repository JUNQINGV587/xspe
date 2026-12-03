;; COERCE of a list to a typed vector type, (simple-array et (n)), (vector
;; et n), (array et (*)): a vector of that element type with the list's
;; elements (an RSP test's program words, tests/isa/mips/rspprog.lisp)

(let ((a (coerce '(1 2 #xFFFFFFFF) '(simple-array (unsigned-byte 32) (*))))
      (b (coerce '(7 8) '(vector (unsigned-byte 8) 2)))
      (c (coerce '(5) '(array (unsigned-byte 16) (1)))))
  (format t "~A ~A ~A~%" (length a) (aref a 2) (typep a '(simple-array (unsigned-byte 32) (*))))
  (format t "~A ~A~%" (aref b 0) (aref b 1))
  (format t "~A ~A~%" (length c) (aref c 0)))
