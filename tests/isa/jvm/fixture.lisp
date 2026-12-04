;;;; fixture.lisp - the records a runtime would build, written by hand for sem.lisp: classes, methods, fields, an RCP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The object model of src/isa/jvm/state.lisp, in guest memory, as if a
;;;; runtime had loaded and linked these classes (none is a real Java
;;;; class; the names are the test's):
;;;;
;;;;   A     #x20000  an instance of 24 bytes (int field f at +16); vtable
;;;;                  [get]; its Class object at #x20300; its array class
;;;;                  [A at #x20400
;;;;   E F   #x20600 #x20700  Throwables of 16 bytes, no supertypes
;;;;   G     #x20780  a subclass of E (its supertypes: E)
;;;;   [[I [I  #x20C00 #x20C40  int[][] and int[]
;;;;
;;;;   methods  add  #x20800 static (II)I: iload_0 iload_1 iadd ireturn
;;;;            get  #x20840 virtual ()I of A, vtable 0: aload_0 getfield f ireturn
;;;;            nat  #x20880 static native ()V
;;;;            deep #x208C0 static ()V: invokestatic deep (no end)
;;;;            main #x20A00 static: the cases' code at #x10000, 8 locals,
;;;;                 its exception table [0, #x40) -> #x40 for E
;;;;   fields   f #x20900 (int at +16 of A), s #x20940 (static long at #x22000)
;;;;   RCP      #x21000: 1 add, 2 f, 3 A, 4 get, 5 the Integer 123456, 6-7 the
;;;;            Long #x100000002, 8 a String not resolved, 9 s, 10 E,
;;;;            11 [[I, 12 deep, 13 nat
;;;;   xcls     NullPointerException and ArrayIndexOutOfBoundsException: E;
;;;;            ArithmeticException: F; NegativeArraySizeException: G

(in-package :isa.jvm)

(defconstant +rcp+ #x21000)
(defconstant +main+ #x20A00)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *fixture-words*
    (let ((w nil))
      (flet ((at (a &rest vs) (loop for v in vs for i from 0 do (push (list (+ a (* 4 i)) v) w))))
        ;; classes: super rcp size vtable nvtable flags elem supers nsupers itable nitable mirror arrayof
        (at #x20000 0 +rcp+ 24 #x20100 1 0 0 #x20200 0 0 0 #x20300 #x20400)
        (at #x20100 #x20840)
        (at #x20400 0 +rcp+ 16 0 0 0 #x20000 #x20200 0 0 0 0 0)
        (at #x20600 0 +rcp+ 16 0 0 0 0 #x20200 0 0 0 0 0)
        (at #x20700 0 +rcp+ 16 0 0 0 0 #x20200 0 0 0 0 0)
        (at #x20780 #x20600 +rcp+ 16 0 0 0 0 #x207C0 1 0 0 0 0)
        (at #x207C0 #x20600)
        (at #x20C00 0 +rcp+ 16 0 0 0 #x20C40 #x20200 0 0 0 0 0)
        (at #x20C40 0 +rcp+ 16 0 0 0 10 #x20200 0 0 0 0 0)
        ;; methods: code locals stack args flags class index xtab nxtab ret native
        (at #x20800 #x11000 2 2 2 #x0008 #x20000 #xFFFFFFFF 0 0 1 0)
        (at #x20840 #x11100 1 1 1 #x0000 #x20000 0 0 0 1 0)
        (at #x20880 0 0 0 0 #x0108 #x20000 #xFFFFFFFF 0 0 0 7)
        (at #x208C0 #x11200 0 0 0 #x0008 #x20000 #xFFFFFFFF 0 0 0 0)
        (at #x20A00 #x10000 8 16 0 #x0008 #x20000 #xFFFFFFFF #x20B00 1 0 0)
        (at #x20B00 0 #x40 #x40 #x20600)
        ;; fields: where kind class
        (at #x20900 16 73 #x20000)
        (at #x20940 #x22000 74 #x20000)
        ;; the RCP: tag value
        (at (+ +rcp+ 8) 10 #x20800 9 #x20900 7 #x20000 10 #x20840 3 123456 5 1 0 2 8 0 9 #x20940
            7 #x20600 7 #x20C00 10 #x208C0 10 #x20880)
        ;; code
        (at #x11000 #x1A1B60AC)
        (at #x11100 #x2AB40002 #xAC000000)
        (at #x11200 #xB8000C00))
      (coerce (loop for (a v) in (reverse w) append (list a v)) '(simple-array (unsigned-byte 32) (*))))))

(defmacro define-fixture ()
  `(progn
     (defparameter *fixture* (coerce ',(coerce *fixture-words* 'list)
                                     '(simple-array (unsigned-byte 32) (,(length *fixture-words*)))))
     (declaim (type (simple-array (unsigned-byte 32) (,(length *fixture-words*))) *fixture*))))
(define-fixture)

(defun fixture (cpu)
  (declare (type jvm cpu))
  (dotimes (i (floor (length *fixture*) 2))
    (mem-write 32 (aref *fixture* (* 2 i)) (aref *fixture* (+ (* 2 i) 1))))
  (mem-write 32 #x22000 0)
  (mem-write 32 #x22004 0)
  (dotimes (i 32) (setf (aref (jvm-xcls cpu) i) 0))
  (setf (aref (jvm-xcls cpu) +exc-null+) #x20600
        (aref (jvm-xcls cpu) +exc-bound+) #x20600
        (aref (jvm-xcls cpu) +exc-arith+) #x20700
        (aref (jvm-xcls cpu) +exc-negsize+) #x20780)
  nil)
