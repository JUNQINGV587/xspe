;;;; swfread.lisp - SWF container parser tests (src/lib/swf.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.avm2)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *test-swf-bytes*
    (avm2-swf-bytes
      (avm2-abc-bytes
        :strings '("hello")
        :methods (list '(:code ((returnvoid))))))))

(defconstant +swf-size+ (length *test-swf-bytes*))
(defmacro def-swf-arr ()
  `(progn
     (declaim (type (simple-array (unsigned-byte 8) (,+swf-size+)) *test-swf*))
     (defparameter *test-swf*
       (make-array ,+swf-size+ :element-type '(unsigned-byte 8) :initial-contents ',*test-swf-bytes*))))
(def-swf-arr)

(defconstant +ea+ #x100000)
(defconstant +dst+ #x200000)
(defconstant +ix+ #x300000)

(defun try-swf (what sz room)
  (declare (type (unsigned-byte 32) sz room))
  (host-write-string what)
  (host-write-dec (swf-parse +ea+ sz +dst+ #x10000 +ix+ room))
  (host-newline)
  nil)

(defun main ()
  (put-table +ea+ *test-swf* 0 +swf-size+)
  (try-swf "parse: " +swf-size+ #x10000)
  (host-write-string "ver=") (host-write-udec (mem-read 32 (+ +ix+ swf-ix-ver)))
  (host-write-string " fps=") (host-write-udec (ash (mem-read 32 (+ +ix+ swf-ix-fps)) -8))
  (host-write-string " frames=") (host-write-udec (mem-read 32 (+ +ix+ swf-ix-frames)))
  (host-write-string " attrs=") (host-write-hex (mem-read 32 (+ +ix+ swf-ix-attrs)) 2)
  (host-write-string " abc-cnt=") (host-write-udec (mem-read 32 (+ +ix+ swf-ix-abc-cnt)))
  (host-write-string " tags=") (host-write-udec (mem-read 32 (+ +ix+ swf-ix-ntags)))
  (host-newline)
  (try-swf "short: " 4 #x10000)
  (try-swf "no room: " +swf-size+ 16)
  (mem-write 8 +ea+ 90) ; 'Z' -> ZWS
  (try-swf "zws: " +swf-size+ #x10000)
  (mem-write 8 +ea+ 66) ; 'B' -> bad magic
  (try-swf "bad: " +swf-size+ #x10000)
  0)
