;;;; clsread.lisp - the class reader (src/lib/jclass.lisp) on JvmTest (jvmtest.lisp) and on broken copies of it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The class file's bytes are made at compile time by the assembler; the
;;;; reader runs on them in guest memory and prints the index: the
;;;; version (49.0), the counts, and each method's name, code length,
;;;; maximums and exception table. Then the failures: a wrong magic and a
;;;; short file are FMT-E-FORMAT (-2), the major version 66 FMT-E-UNSUPPORTED
;;;; (-7), no room for the tables FMT-E-SPACE (-6).

(in-package :isa.jvm)

(defmacro jvmtest-octets ()
  (let ((l (jvm-class-bytes :se21 *jvmtest*)))
    `(make-array ,(length l) :element-type '(unsigned-byte 8) :initial-contents ',l)))
(defconstant +jvmtest-size+ (length (jvm-class-bytes :se21 *jvmtest*)))

(defmacro define-jvmtest-file ()
  `(progn (declaim (type (simple-array (unsigned-byte 8) (,+jvmtest-size+)) *jvmtest-file*))
          (defparameter *jvmtest-file* (jvmtest-octets))))
(define-jvmtest-file)

(defconstant +cf+ #x100000)
(defconstant +ix+ #x200000)

(defun cls-load ()
  (lib:put-table +cf+ *jvmtest-file* 0 +jvmtest-size+)
  nil)

(defun cls-word (k) (declare (type (unsigned-byte 32) k)) (mem-read 32 (+ +ix+ k)))

(defun cls-utf8 (i)
  "print constant pool entry I, a CONSTANT_Utf8"
  (declare (type (unsigned-byte 32) i))
  (let ((o (lib:jclass-cp-offset +ix+ i)))
    (lib:host-write-bytes (+ +cf+ o 3) (lib:ju16 +cf+ (+ o 1)))))

(defun cls-show ()
  (host-write-string "version ") (host-write-dec (cls-word lib:jclass-ix-major))
  (host-write-string ".") (host-write-dec (cls-word lib:jclass-ix-minor))
  (host-write-string " cp ") (host-write-dec (cls-word lib:jclass-ix-cpcount))
  (host-write-string " this ")
  (cls-utf8 (lib:ju16 +cf+ (+ (lib:jclass-cp-offset +ix+ (cls-word lib:jclass-ix-this)) 1)))
  (host-write-string " fields ") (host-write-dec (cls-word lib:jclass-ix-nfields))
  (host-write-string " methods ") (host-write-dec (cls-word lib:jclass-ix-nmethods))
  (host-newline)
  (dotimes (k (cls-word lib:jclass-ix-nfields))
    (let ((f (+ (cls-word lib:jclass-ix-fields) (* k lib:jclass-field-size))))
      (host-write-string " field ") (cls-utf8 (mem-read 32 (+ f lib:jclass-f-name)))
      (host-write-string " ") (cls-utf8 (mem-read 32 (+ f lib:jclass-f-desc)))
      (host-write-string " access ") (host-write-hex (mem-read 32 (+ f lib:jclass-f-access)) 4)
      (host-newline)))
  (dotimes (k (cls-word lib:jclass-ix-nmethods))
    (let ((m (+ (cls-word lib:jclass-ix-methods) (* k lib:jclass-method-size))))
      (host-write-string " method ") (cls-utf8 (mem-read 32 (+ m lib:jclass-m-name)))
      (cls-utf8 (mem-read 32 (+ m lib:jclass-m-desc)))
      (host-write-string " code ") (host-write-dec (mem-read 32 (+ m lib:jclass-m-codelen)))
      (host-write-string " at ") (host-write-hex (mem-read 32 (+ m lib:jclass-m-code)) 4)
      (host-write-string " stack ") (host-write-dec (mem-read 32 (+ m lib:jclass-m-maxstack)))
      (host-write-string " locals ") (host-write-dec (mem-read 32 (+ m lib:jclass-m-maxlocals)))
      (host-write-string " catch ") (host-write-dec (mem-read 32 (+ m lib:jclass-m-nxtab)))
      (host-newline)))
  nil)

(defun cls-try (what size room)
  (declare (type (unsigned-byte 32) size room))
  (host-write-string what)
  (host-write-dec (lib:jclass-parse +cf+ size +ix+ room))
  (host-newline)
  nil)

(defun main ()
  (cls-load)
  (cls-try "parse: " +jvmtest-size+ #x10000)
  (cls-show)
  (cls-try "short: " (- +jvmtest-size+ 1) #x10000)
  (cls-try "no room: " +jvmtest-size+ 100)
  (mem-write 8 (+ +cf+ 7) 66)
  (cls-try "major 66: " +jvmtest-size+ #x10000)
  (mem-write 8 (+ +cf+ 7) 49)
  (mem-write 8 +cf+ #xCB)
  (cls-try "magic: " +jvmtest-size+ #x10000)
  0)
