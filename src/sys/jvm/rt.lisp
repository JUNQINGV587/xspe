;;;; rt.lisp - the runtime at work: resolution, the native methods (System.out.println), the run loop.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The instructions stop at what they leave to a runtime (src/isa/jvm/
;;;; README.md): :unresolved, a constant pool entry still 0, which
;;;; RT-RESOLVE fills ([JVMS21] 5.4.3) before the instruction runs again;
;;;; :native, a native method, which RT-NATIVE runs in the place of the
;;;; invoke ([JVMS21] 2.5.6, 6.5.invokevirtual "Native methods"). Take
;;;; this file and link.lisp away and the instructions stay as they are:
;;;; they stop there.
;;;;
;;;; The natives are the few of java.lang.Object and java.io.PrintStream
;;;; that a static main printing values needs; their behaviour is the
;;;; Java SE API's (println of an int, a long, a boolean, a char and a
;;;; String, JLS21 5.1.11 for the decimal forms), written here, no JDK
;;;; code.

(in-package :sys.jvm)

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
(defun rt-system (cpu)
  (declare (type jvm cpu))
  (let ((ps (rt-new cpu 16 (bclass "java/io/PrintStream") 0))
        (out (rt-alloc +field-record+)) (store (rt-alloc 8)))
    (setq *rt-natives* (rt-alloc (* +rt-nnatives+ +method-record+)) *rt-scratch* (rt-alloc 8))
    (when (or (= ps 0) (= out 0) (= store 0) (= *rt-natives* 0) (= *rt-scratch* 0)) (return-from rt-system 0))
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
(defun rt-string (cpu u)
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

(defun rt-field (i)
  "the field record of the Fieldref I, or 0 (stopped)"
  (declare (type u32 i))
  (let* ((cn (cp-ref (cp-ref i))) (nat (cp-ref2 i)) (name (cp-ref nat)) (desc (cp-ref2 nat)))
    (if (and (utf8-is cn "java/lang/System") (utf8-is name "out") (utf8-is desc "Ljava/io/PrintStream;"))
        *rt-out*
        (let ((c (rt-class-named cn)))
          (cond ((= c 0) 0)
                ((/= c *rt-class*) (stop +rt-no-field+ i))
                (t (dotimes (k *rt-nfields*)
                     (let ((f (+ (ixw jclass-ix-fields) (* k jclass-field-size))))
                       (when (and (utf8-eq name (mem-read 32 (+ f jclass-f-name)))
                                  (utf8-eq desc (mem-read 32 (+ f jclass-f-desc))))
                         (return-from rt-field (+ *rt-fields* (* k +field-record+))))))
                   (stop +rt-no-field+ i)))))))

(defun rt-method (i)
  "the method record of the Methodref or InterfaceMethodref I, or 0 (stopped)"
  (declare (type u32 i))
  (let* ((cn (cp-ref (cp-ref i))) (nat (cp-ref2 i)) (name (cp-ref nat)) (desc (cp-ref2 nat))
         (nm (native-named cn name desc)))
    (if (/= nm 0)
        nm
        (let ((c (rt-class-named cn)))
          (cond ((= c 0) 0)
                ((/= c *rt-class*) (stop +rt-no-method+ i))
                (t (let ((m (rt-method-named name desc)))
                     (if (= m 0) (stop +rt-no-method+ i) m))))))))

(defun rt-resolve (cpu i)
  "fill the run-time constant pool's entry I -> 1, or 0 (stopped)"
  (declare (type jvm cpu) (type u32 i))
  (let* ((e (+ *rt-rcp* (* 8 i))) (tag (mem-read 32 e))
         (v (cond ((/= (mem-read 32 (+ e 4)) 0) (stop +rt-cp-kind+ i))  ; a Class's mirror: not made (a gap)
                  ((= tag +cp-class+) (rt-class-named (cp-ref i)))
                  ((= tag +cp-string+) (rt-string cpu (cp-ref i)))
                  ((= tag +cp-fieldref+) (rt-field i))
                  ((or (= tag +cp-methodref+) (= tag +cp-imethodref+)) (rt-method i))
                  (t (stop +rt-cp-kind+ i)))))
    (declare (type u32 tag v))
    (if (= v 0) 0 (progn (mem-write 32 (+ e 4) v) 1))))

;;; the natives

(defun rt-print-string (s)
  (declare (type u32 s))
  (if (= s 0)
      (host-write-string "null")
      (let ((a (mem-read 32 (+ s +obj-header+))))
        (host-write-bytes (+ a +obj-header+) (mem-read 32 (+ a +obj-length+))))))

(defun rt-native (cpu m)
  "run the native method M in the place of the invoke at pc -> 1, or 0 (stopped)"
  (declare (type jvm cpu) (type u32 m))
  (let* ((base (logand (- (jvm-sp cpu) (mem-read 32 (+ m +method-args+))) #xFFFF))
         (a1 (aref (jvm-slots cpu) (logand (+ base 1) #xFFFF)))
         (a2 (aref (jvm-slots cpu) (logand (+ base 2) #xFFFF))))
    (declare (type u32 base a1 a2))
    (case (mem-read 32 (+ m +method-native+))
      (1 nil)
      (2 (rt-print-string a1) (host-newline))
      (3 (host-write-dec (if (>= a1 #x80000000) (- a1 #x100000000) a1)) (host-newline))
      (4 (let ((v (logior (ash a2 32) a1)))
           (declare (type u64 v))
           (host-write-dec (if (>= v #x8000000000000000) (- v #x10000000000000000) v))
           (host-newline)))
      (5 (host-newline))
      (6 (host-write-string (if (= a1 0) "false" "true")) (host-newline))
      (7 (mem-write 8 *rt-scratch* (logand a1 #xFF)) (host-write-bytes *rt-scratch* 1) (host-newline))
      (t (return-from rt-native (stop +rt-no-native+ m))))
    ;; the invoke done: its arguments taken, pc past it ([JVMS21] 6.5.invokeinterface is 5 bytes)
    (let ((pc (+ (jvm-pc cpu) (if (= (mem-read 8 (jvm-pc cpu)) #xB9) 5 3))))
      (setf (jvm-sp cpu) base (jvm-pc cpu) pc (jvm-npc cpu) pc (jvm-exc cpu) 0 (jvm-xarg cpu) 0))
    1))

;;; the run

;; (rt-run model cpu budget): run CPU with MODEL's instructions, the
;; runtime taking each stop, up to the thread's halt, a stop of the
;; runtime, or BUDGET instructions
(defmacro rt-run (model cpu budget)
  `(let ((n 0))
     (declare (type u64 n))
     (loop
       (when (or (/= *rt-stop* +rt-ok+) (/= (jvm-halt ,cpu) +halt-run+)) (return))
       (when (>= n ,budget) (stop +rt-budget+ 0) (return))
       (setq n (+ n (jvm-run ,model ,cpu 1000000)))
       (let ((x (jvm-exc ,cpu)) (a (jvm-xarg ,cpu)))
         (cond ((= x 0) nil)
               ((= x +exc-unresolved+) (when (= (rt-resolve ,cpu a) 1) (setf (jvm-exc ,cpu) 0 (jvm-xarg ,cpu) 0)))
               ((= x +exc-native+) (rt-native ,cpu a))
               ((= x +exc-refused+) (stop +rt-refused+ a))
               ((= x +exc-illegal+) (stop +rt-illegal+ (jvm-pc ,cpu)))
               (t (stop +rt-pending+ x)))))
     n))

(defmacro class-name-of (c)
  `(cond ,@(loop for (name) in *rt-builtins* for k from 0
                 collect `((= ,c (aref *rt-classes* ,k)) (host-write-string ,(substitute #\. #\/ name))))
         ((= ,c *rt-class*)
          (let ((u (cp-ref (ixw jclass-ix-this))))
            (host-write-bytes (+ +rt-cf+ (cpo u) 3) (cf16 (+ (cpo u) 1)))))
         (t (host-write-string "?"))))

(defmacro stop-name (why)
  `(case ,why
     ,@(loop for (k s) in '((1 "not a class file") (2 "class file version") (3 "no such class")
                            (4 "no such field") (5 "no such method") (6 "array class by name")
                            (7 "static initializer") (8 "constant pool kind") (9 "refused")
                            (10 "illegal instruction") (11 "exception pending") (12 "no room")
                            (13 "native method") (14 "no main") (15 "instruction budget"))
             collect `(,k (host-write-string ,s)))
     (t (host-write-string "?"))))

(defun rt-report (cpu)
  "after RT-RUN: print an uncaught exception or why the runtime stopped"
  (declare (type jvm cpu))
  (cond ((= (jvm-halt cpu) +halt-uncaught+)
         (host-write-string "Exception in thread \"main\" ")
         (class-name-of (mem-read 32 (+ (jvm-xarg cpu) +obj-klass+)))
         (host-newline))
        ((/= *rt-stop* +rt-ok+)
         (host-write-string "jvm: stopped: ") (stop-name *rt-stop*)
         (host-write-string " ") (host-write-hex *rt-arg* 8)
         (host-newline)))
  nil)
