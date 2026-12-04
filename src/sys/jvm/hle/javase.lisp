;;;; javase.lisp - the HLE of the Java SE class library: java.lang's classes the machine needs, System.out.println.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The JVM's HLE area (machine.cmake's XSPE_MACHINE_HLE_AREAS): the few
;;;; classes of the Java SE API that a static main printing values needs,
;;;; made as records with no Java code (src/isa/jvm/state.lisp):
;;;; java.lang.Object, String, System and java.io.PrintStream, and the
;;;; Throwables that the virtual machine throws, with their superclasses
;;;; ([JVMS21] 2.10, each instruction's "Run-time Exceptions"). Their
;;;; methods are natives: Object.<init> and PrintStream.println of a
;;;; String, an int, a long, a boolean, a char and of nothing, with the
;;;; behaviour of the Java SE API ([JLS21] 5.1.11 for the decimal forms),
;;;; written here, no JDK code. It defines again the hooks of link.lisp;
;;;; the loader, the instructions and the run loop do not depend on it.
;;;;
;;;; Gaps: a Throwable keeps no message and no stack trace, and the
;;;; virtual machine's own are made without their constructor run (state:
;;;; jvm-new-throwable); a String is a byte[] of its modified UTF-8 taken
;;;; as Latin-1.

(in-package :sys.jvm)

;;; the built-in classes: (name superclass size), in order; the
;;; superclass is an earlier entry. The Throwables have no fields: their
;;; message and stack trace are not kept (a gap).
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rt-builtins*
    '(("java/lang/Object" nil 16)
      ("java/lang/String" "java/lang/Object" 24)          ; +16: a byte[] of the characters
      ("java/lang/System" "java/lang/Object" 16)
      ("java/io/PrintStream" "java/lang/Object" 16)
      ("java/lang/Throwable" "java/lang/Object" 16)
      ("java/lang/Exception" "java/lang/Throwable" 16)
      ("java/lang/RuntimeException" "java/lang/Exception" 16)
      ("java/lang/ArithmeticException" "java/lang/RuntimeException" 16)
      ("java/lang/NullPointerException" "java/lang/RuntimeException" 16)
      ("java/lang/IndexOutOfBoundsException" "java/lang/RuntimeException" 16)
      ("java/lang/ArrayIndexOutOfBoundsException" "java/lang/IndexOutOfBoundsException" 16)
      ("java/lang/NegativeArraySizeException" "java/lang/RuntimeException" 16)
      ("java/lang/ArrayStoreException" "java/lang/RuntimeException" 16)
      ("java/lang/ClassCastException" "java/lang/RuntimeException" 16)
      ("java/lang/IllegalMonitorStateException" "java/lang/RuntimeException" 16)
      ("java/lang/Error" "java/lang/Throwable" 16)
      ("java/lang/VirtualMachineError" "java/lang/Error" 16)
      ("java/lang/OutOfMemoryError" "java/lang/VirtualMachineError" 16)
      ("java/lang/StackOverflowError" "java/lang/VirtualMachineError" 16)
      ("java/lang/LinkageError" "java/lang/Error" 16)
      ("java/lang/IncompatibleClassChangeError" "java/lang/LinkageError" 16)
      ("java/lang/AbstractMethodError" "java/lang/IncompatibleClassChangeError" 16)
      ("java/lang/InstantiationError" "java/lang/IncompatibleClassChangeError" 16)))
  (defun builtin (name) (or (position name *rt-builtins* :key #'first :test #'string=) (error "no built-in ~A" name)))
  ;; the class the virtual machine throws for each exception code (state.lisp)
  (defparameter *rt-xcls*
    '((2 "java/lang/NullPointerException") (3 "java/lang/ArrayIndexOutOfBoundsException")
      (4 "java/lang/ArithmeticException") (5 "java/lang/NegativeArraySizeException")
      (6 "java/lang/ArrayStoreException") (7 "java/lang/ClassCastException")
      (8 "java/lang/IllegalMonitorStateException") (9 "java/lang/OutOfMemoryError")
      (10 "java/lang/StackOverflowError") (11 "java/lang/AbstractMethodError")
      (12 "java/lang/IncompatibleClassChangeError") (13 "java/lang/InstantiationError"))))

(defconstant +rt-nbuiltins+ (length *rt-builtins*))
(defmacro define-classes ()
  `(progn (declaim (type (simple-array u32 (,+rt-nbuiltins+)) *rt-classes*))
          (defparameter *rt-classes* (make-array ,+rt-nbuiltins+ :element-type 'u32 :initial-element 0))))
(define-classes)

;; the class record of the built-in class NAME
(defmacro bclass (name) `(aref *rt-classes* ,(builtin name)))

(defmacro make-builtins ()
  `(progn ,@(loop for (name super size) in *rt-builtins* for k from 0
                  collect `(setf (aref *rt-classes* ,k)
                                 (rt-class ,(if super `(aref *rt-classes* ,(builtin super)) 0) ,size 1 0)))))

(defmacro set-xcls (cpu)
  `(progn (dotimes (i 32) (setf (aref (jvm-xcls ,cpu) i) 0))
          ,@(loop for (code name) in *rt-xcls*
                  collect `(setf (aref (jvm-xcls ,cpu) ,code) (aref *rt-classes* ,(builtin name))))))


;; the built-in class whose name is the Utf8 entry U -> its index, or #xFFFF
(defmacro builtin-named (u)
  `(cond ,@(loop for (name) in *rt-builtins* for k from 0 collect `((utf8-is ,u ,name) ,k))
         (t #xFFFF)))

;;; the native methods: (id class name descriptor argument-slots)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *rt-native-list*
    '((1 "java/lang/Object" "<init>" "()V" 1)
      (2 "java/io/PrintStream" "println" "(Ljava/lang/String;)V" 2)
      (3 "java/io/PrintStream" "println" "(I)V" 2)
      (4 "java/io/PrintStream" "println" "(J)V" 3)
      (5 "java/io/PrintStream" "println" "()V" 1)
      (6 "java/io/PrintStream" "println" "(Z)V" 2)
      (7 "java/io/PrintStream" "println" "(C)V" 2))))
(declaim (type u32 *rt-out* *rt-natives*))
(defparameter *rt-out* 0)          ; the field record of java.lang.System.out
(defparameter *rt-natives* 0)      ; the native method records, by id
(defconstant +rt-nnatives+ (+ 1 (length *rt-native-list*)))

(declaim (type u32 *rt-scratch*))
(defparameter *rt-scratch* 0)      ; a byte of guest memory for a char's output

(defmacro make-natives ()
  `(progn ,@(loop for (id cls nil nil args) in *rt-native-list*
                  collect `(let ((r (+ *rt-natives* ,(* id +method-record+))))
                             (mem-write 32 (+ r +method-args+) ,args)
                             (mem-write 32 (+ r +method-flags+) ,(logior +acc-native+ 1))
                             (mem-write 32 (+ r +method-class+) (aref *rt-classes* ,(builtin cls)))
                             (mem-write 32 (+ r +method-index+) #xFFFFFFFF)
                             (mem-write 32 (+ r +method-ret+) +ret-void+)
                             (mem-write 32 (+ r +method-native+) ,id)))))

;; java.lang.System.out: a PrintStream in a static field; the natives
(defun hle-start (cpu)
  (declare (type jvm cpu))
  (let ((ps (rt-new cpu 16 (bclass "java/io/PrintStream") 0))
        (out (rt-alloc +field-record+)) (store (rt-alloc 8)))
    (setq *rt-natives* (rt-alloc (* +rt-nnatives+ +method-record+)) *rt-scratch* (rt-alloc 8))
    (when (or (= ps 0) (= out 0) (= store 0) (= *rt-natives* 0) (= *rt-scratch* 0)) (return-from hle-start 0))
    (mem-write 32 store ps)
    (mem-write 32 (+ out +field-where+) store)
    (mem-write 32 (+ out +field-kind+) 76)
    (mem-write 32 (+ out +field-class+) (bclass "java/lang/System"))
    (setq *rt-out* out)
    (make-natives)
    1))

;;; resolution [JVMS21] 5.4.3

;; a String of the Utf8 entry U ([JVMS21] 5.1: the same string for the
;; same entry, as the entry keeps it): a byte[] of its bytes at +16
(defun hle-string (cpu u)
  (declare (type jvm cpu) (type u32 u))
  (let* ((n (cf16 (+ (cpo u) 1))) (a (rt-new cpu (+ +obj-header+ n) +t-byte+ n)))
    (declare (type u32 n a))
    (if (= a 0)
        0
        (let ((s (rt-new cpu 24 (bclass "java/lang/String") 0)))
          (dotimes (k n) (mem-write 8 (+ a +obj-header+ k) (cf8 (+ (cpo u) 3 k))))
          (when (/= s 0) (mem-write 32 (+ s +obj-header+) a))
          s))))

;; the native of the class named CN (a Utf8 index), NAME and DESC, or 0
(defmacro native-named (cn name desc)
  `(cond ,@(loop for (id cls n d) in *rt-native-list*
                 collect `((and (utf8-is ,cn ,cls) (utf8-is ,name ,n) (utf8-is ,desc ,d))
                           (+ *rt-natives* ,(* id +method-record+))))
         (t 0)))


;;; ---- the hooks of link.lisp ---------------------------------------------------------------

(defun hle-classes () (make-builtins) nil)
(defun hle-class-named (u)
  (declare (type u32 u))
  (let ((k (builtin-named u))) (if (= k #xFFFF) 0 (aref *rt-classes* k))))
(defun hle-object () (bclass "java/lang/Object"))
(defun hle-xcls (cpu) (declare (type jvm cpu)) (set-xcls cpu) nil)

(defun hle-field (i cn name desc)
  (declare (type u32 i cn name desc) (ignorable i))
  (if (and (utf8-is cn "java/lang/System") (utf8-is name "out") (utf8-is desc "Ljava/io/PrintStream;"))
      *rt-out*
      0))

(defun hle-method (i cn name desc)
  (declare (type u32 i cn name desc) (ignorable i))
  (native-named cn name desc))

(defun print-string (s)
  (declare (type u32 s))
  (if (= s 0)
      (host-write-string "null")
      (let ((a (mem-read 32 (+ s +obj-header+))))
        (host-write-bytes (+ a +obj-header+) (mem-read 32 (+ a +obj-length+))))))

;; the native M on its arguments at the stack's top; the machine pops them
(defun hle-native (cpu m)
  (declare (type jvm cpu) (type u32 m))
  (let* ((base (logand (- (jvm-sp cpu) (mem-read 32 (+ m +method-args+))) #xFFFF))
         (a1 (aref (jvm-slots cpu) (logand (+ base 1) #xFFFF)))
         (a2 (aref (jvm-slots cpu) (logand (+ base 2) #xFFFF))))
    (declare (type u32 base a1 a2))
    (case (mem-read 32 (+ m +method-native+))
      (1 nil)
      (2 (print-string a1) (host-newline))
      (3 (host-write-dec (if (>= a1 #x80000000) (- a1 #x100000000) a1)) (host-newline))
      (4 (let ((v (logior (ash a2 32) a1)))
           (declare (type u64 v))
           (host-write-dec (if (>= v #x8000000000000000) (- v #x10000000000000000) v))
           (host-newline)))
      (5 (host-newline))
      (6 (host-write-string (if (= a1 0) "false" "true")) (host-newline))
      (7 (mem-write 8 *rt-scratch* (logand a1 #xFF)) (host-write-bytes *rt-scratch* 1) (host-newline))
      (t (return-from hle-native (stop +rt-no-native+ m))))
    1))

(defmacro builtin-name-of (c)
  `(cond ,@(loop for (name) in *rt-builtins* for k from 0
                 collect `((= ,c (aref *rt-classes* ,k)) (host-write-string ,(substitute #\. #\/ name)) 1))
         (t 0)))
(defun hle-class-name (c) (declare (type u32 c)) (builtin-name-of c))
