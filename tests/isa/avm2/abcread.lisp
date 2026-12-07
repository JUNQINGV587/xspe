;;;; abcread.lisp - ABC v46.16 binary parser tests (src/lib/abc.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *test-abc-bytes*
    (avm2-abc-bytes
      :ints '(-9 42)
      :uints '(100)
      :doubles '(3.5d0)
      :strings '("" "trace" "hello")
      :namespaces '((22 1))
      :multinames '((7 1 2))
      :methods (list '(:nparams 0 :locals 4 :maxstack 8 :code ((pushstring 3) (returnvalue)))))))

(defconstant +abc-size+ (length *test-abc-bytes*))
(defmacro def-abc-arr ()
  `(progn
     (declaim (type (simple-array (unsigned-byte 8) (,+abc-size+)) *test-abc*))
     (defparameter *test-abc*
       (make-array ,+abc-size+ :element-type '(unsigned-byte 8) :initial-contents ',*test-abc-bytes*))))
(def-abc-arr)

(defconstant +ea+ #x100000)
(defconstant +ix+ #x200000)

(defun try-abc (what sz room)
  (declare (type (unsigned-byte 32) sz room))
  (host-write-string what)
  (host-write-dec (abc-parse +ea+ sz +ix+ room))
  (host-newline)
  nil)

(defun main ()
  (put-table +ea+ *test-abc* 0 +abc-size+)
  (try-abc "parse: " +abc-size+ #x10000)
  (host-write-string "ver=") (host-write-udec (mem-read 32 (+ +ix+ abc-ix-major)))
  (host-write-string ".") (host-write-udec (mem-read 32 (+ +ix+ abc-ix-minor)))
  (host-write-string " ints=") (host-write-udec (mem-read 32 (+ +ix+ abc-ix-nint)))
  (host-write-string " int1=") (host-write-hex (mem-read 32 (+ (mem-read 32 (+ +ix+ abc-ix-ints)) 4)) 8)
  (host-write-string " strs=") (host-write-udec (mem-read 32 (+ +ix+ abc-ix-nstr)))
  (host-write-string " methods=") (host-write-udec (mem-read 32 (+ +ix+ abc-ix-nmethod)))
  (host-write-string " bodies=") (host-write-udec (mem-read 32 (+ +ix+ abc-ix-nbody)))
  (host-newline)
  (try-abc "short: " 2 #x10000)
  (try-abc "no room: " +abc-size+ 16)
  (mem-write 8 (+ +ea+ 2) 47) ; major 47
  (try-abc "major 47: " +abc-size+ #x10000)
  0)
