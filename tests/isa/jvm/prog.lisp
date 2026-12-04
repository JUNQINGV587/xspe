;;;; prog.lisp - our own class JvmTest (jvmtest.lisp) run by the runtime (src/sys/jvm) on each loaded model.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Its class file, made at compile time, is loaded and linked and its
;;;; main run to its return. The lines are those jvmtest.lisp lists, which a
;;;; JDK's java prints for the same bytes. JvmTest is of version 49.0: the
;;;; model jdk102 (45.3) refuses it, as a JDK 1.0.2 would ([JVMS21] 4.1).

(in-package :sys.jvm)

(defmacro jvmtest-octets ()
  (let ((l (jvm-class-bytes :se21 isa.jvm::*jvmtest*)))
    `(make-array ,(length l) :element-type '(unsigned-byte 8) :initial-contents ',l)))
(defconstant +jvmtest-size+ (length (jvm-class-bytes :se21 isa.jvm::*jvmtest*)))
(defmacro define-jvmtest-file ()
  `(progn (declaim (type (simple-array (unsigned-byte 8) (,+jvmtest-size+)) *jvmtest-file*))
          (defparameter *jvmtest-file* (jvmtest-octets))))
(define-jvmtest-file)

(defvar *cpu* (make-jvm))
(declaim (type jvm *cpu*))

(defmacro run-models ()
  `(progn
     ,@(loop for m in (jvm-models)
             collect `(progn
                        (host-write-string ,(format nil "~(~A~):" m)) (host-newline)
                        (put-table +rt-cf+ *jvmtest-file* 0 +jvmtest-size+)
                        (when (and (= (rt-load +jvmtest-size+ ,(jvm-model-prop m :max-major)) 1)
                                   (= (rt-start *cpu*) 1))
                          (rt-run ,m *cpu* 100000000))
                        (rt-report *cpu*)))))

(define-entry main "main" ()
  (run-models))

#-ctil (main)
