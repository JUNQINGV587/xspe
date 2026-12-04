;;;; link.lisp - the runtime's classes: the built-in ones, one class file loaded and linked, the first frame.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The HLE layer of the JVM: what the instructions leave to a runtime
;;;; (src/isa/jvm/README.md, "The runtime"). It builds the records of the
;;;; object model (src/isa/jvm/state.lisp) in guest memory:
;;;;
;;;;   - the built-in classes (*RT-BUILTINS*): java.lang.Object, String,
;;;;     System and java.io.PrintStream, and the Throwables that the
;;;;     virtual machine throws, with their superclasses ([JVMS21] 2.10,
;;;;     each instruction's "Run-time Exceptions"); no Java code of them is
;;;;     run: their few methods are natives (rt.lisp);
;;;;   - one class from a class file (src/lib/jclass.lisp): its run-time
;;;;     constant pool, its fields, its methods and their exception tables,
;;;;     its vtable ([JVMS21] 5.3, 5.4).
;;;;
;;;; What it cannot do yet it does not do: it stops (*RT-STOP*) with a named
;;;; reason (+RT-...+ below) and *RT-ARG*. These are gaps: one class file
;;;; only, superclasses from the built-ins only, no interfaces of its own,
;;;; no static initializer (<clinit>, [JVMS21] 5.5) run, no array class by
;;;; name, the strings' modified UTF-8 taken as its bytes (Latin-1), no
;;;; collector.
;;;;
;;;; Guest memory: the class file at +RT-CF+, its index (jclass.lisp) at
;;;; +RT-IX+, the records from +RT-RECORDS+, the heap from +RT-HEAP+.

(in-package :sys.jvm)

(defconstant +rt-cf+ #x00400000)
(defconstant +rt-cf-room+ #x00100000)
(defconstant +rt-ix+ #x00500000)
(defconstant +rt-ix-room+ #x00100000)
(defconstant +rt-records+ #x00600000)
(defconstant +rt-records-end+ #x00800000)
(defconstant +rt-heap+ #x01000000)
(defconstant +rt-heap-end+ #x02000000)

;;; why the runtime stopped
(defconstant +rt-ok+ 0)
(defconstant +rt-format+ 1)        ; the class file is not one (jclass-parse's code in *rt-arg*)
(defconstant +rt-version+ 2)       ; a class file version above the model's ([JVMS21] 4.1); the major in *rt-arg*
(defconstant +rt-no-class+ 3)      ; a class neither built in nor the one loaded; its name's cp index
(defconstant +rt-no-field+ 4)      ; a field not found; the Fieldref's index
(defconstant +rt-no-method+ 5)     ; a method not found; the Methodref's index
(defconstant +rt-array-class+ 6)   ; an array class by name (no such class records made yet)
(defconstant +rt-clinit+ 7)        ; the class has a static initializer, not run
(defconstant +rt-cp-kind+ 8)       ; a constant pool kind not resolved (MethodHandle, MethodType, Dynamic, ...)
(defconstant +rt-refused+ 9)       ; the instruction refused (+REFUSE-...+ in *rt-arg*)
(defconstant +rt-illegal+ 10)      ; not an instruction; its address
(defconstant +rt-pending+ 11)      ; an exception left pending (*rt-arg* its code)
(defconstant +rt-no-heap+ 12)      ; the heap or the records are full
(defconstant +rt-no-native+ 13)    ; a native method the runtime has not; its record
(defconstant +rt-no-main+ 14)      ; no public static void main(String[])
(defconstant +rt-budget+ 15)       ; the instruction budget ran out

(declaim (type u32 *rt-stop* *rt-arg* *rt-top* *rt-size* *rt-class* *rt-rcp* *rt-fields* *rt-nfields*
               *rt-methods* *rt-nmethods* *rt-out* *rt-natives*))
(defparameter *rt-stop* 0)
(defparameter *rt-arg* 0)
(defparameter *rt-top* 0)          ; the records' next free byte
(defparameter *rt-size* 0)         ; the class file's bytes
(defparameter *rt-class* 0)        ; the loaded class's record
(defparameter *rt-rcp* 0)          ; its run-time constant pool
(defparameter *rt-fields* 0)       ; its field records, in the class file's order
(defparameter *rt-nfields* 0)
(defparameter *rt-methods* 0)      ; its method records, in the class file's order
(defparameter *rt-nmethods* 0)
(defparameter *rt-out* 0)          ; the field record of java.lang.System.out
(defparameter *rt-natives* 0)      ; the native method records, by id (rt.lisp)

(defmacro stop (why arg) `(progn (setq *rt-stop* ,why *rt-arg* ,arg) 0))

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

;; N bytes of records, zeroed, 8-aligned -> their address, or 0 (stopped)
(defun rt-alloc (n)
  (declare (type u32 n))
  (let ((a *rt-top*) (e (+ *rt-top* (logand (+ n 7) #xFFFFFFF8))))
    (if (> e +rt-records-end+)
        (stop +rt-no-heap+ n)
        (progn (setq *rt-top* e) (guest-zero a n) a))))

;; a new object on the heap of CPU (header and zeroes), or 0 (stopped)
(defun rt-new (cpu bytes klass length)
  (declare (type jvm cpu) (type u32 bytes klass length))
  (let ((a (jvm-heap cpu)) (n (logand (+ bytes 7) #xFFFFFFF8)))
    (if (> (+ a n) (jvm-hend cpu))
        (stop +rt-no-heap+ bytes)
        (progn (setf (jvm-heap cpu) (+ a n))
               (guest-zero a n)
               (mem-write 32 (+ a +obj-klass+) klass)
               (mem-write 32 (+ a +obj-length+) length)
               a))))

;; a class record: SUPER's subclass of SIZE bytes, its supertypes listed
(defun rt-class (super size flags rcp)
  (declare (type u32 super size flags rcp))
  (let ((c (rt-alloc +class-record+)) (n 0) (s super))
    (declare (type u32 n s))
    (loop (when (= s 0) (return)) (setq n (+ n 1) s (mem-read 32 (+ s +class-super+))))
    (let ((l (rt-alloc (max 4 (* 4 n)))))
      (when (or (= c 0) (= l 0)) (return-from rt-class 0))
      (setq s super n 0)
      (loop (when (= s 0) (return))
            (mem-write 32 (+ l (* 4 n)) s)
            (setq n (+ n 1) s (mem-read 32 (+ s +class-super+))))
      (mem-write 32 (+ c +class-super+) super)
      (mem-write 32 (+ c +class-rcp+) rcp)
      (mem-write 32 (+ c +class-size+) size)
      (mem-write 32 (+ c +class-flags+) flags)
      (mem-write 32 (+ c +class-supers+) l)
      (mem-write 32 (+ c +class-nsupers+) n)
      c)))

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

;;; the class file's names

(defmacro cf8 (p) `(ju8 +rt-cf+ ,p))
(defmacro cf16 (p) `(ju16 +rt-cf+ ,p))
(defmacro cf32 (p) `(ju32 +rt-cf+ ,p))
(defmacro ixw (k) `(mem-read 32 (+ +rt-ix+ ,k)))
(defun cpo (i) (declare (type u32 i)) (jclass-cp-offset +rt-ix+ i))
;; the cp index that entry I (a Class, a String, a NameAndType's first) names
(defun cp-ref (i) (declare (type u32 i)) (if (= (cpo i) 0) 0 (cf16 (+ (cpo i) 1))))
(defun cp-ref2 (i) (declare (type u32 i)) (if (= (cpo i) 0) 0 (cf16 (+ (cpo i) 3))))

;; T when the Utf8 entries A and B hold the same bytes
(defun utf8-eq (a b)
  (declare (type u32 a b))
  (let ((p (cpo a)) (q (cpo b)))
    (and (/= p 0) (/= q 0) (= (cf8 p) +cp-utf8+) (= (cf8 q) +cp-utf8+)
         (= (cf16 (+ p 1)) (cf16 (+ q 1)))
         (let ((n (cf16 (+ p 1))) (k 0))
           (declare (type u32 n k))
           (loop (when (>= k n) (return t))
                 (unless (= (cf8 (+ p 3 k)) (cf8 (+ q 3 k))) (return nil))
                 (setq k (+ k 1)))))))

(defmacro utf8-is (u s) `(jclass-utf8= +rt-cf+ +rt-ix+ ,u ,s))

;; the built-in class whose name is the Utf8 entry U -> its index, or #xFFFF
(defmacro builtin-named (u)
  `(cond ,@(loop for (name) in *rt-builtins* for k from 0 collect `((utf8-is ,u ,name) ,k))
         (t #xFFFF)))

;; the class record that the Utf8 entry U names, or 0 (stopped)
(defun rt-class-named (u)
  (declare (type u32 u))
  (let ((k (builtin-named u)))
    (cond ((/= k #xFFFF) (aref *rt-classes* k))
          ((utf8-eq u (cp-ref (ixw jclass-ix-this))) *rt-class*)
          ((and (/= (cpo u) 0) (= (cf8 (+ (cpo u) 3)) 91)) (stop +rt-array-class+ u))
          (t (stop +rt-no-class+ u)))))

;;; descriptors [JVMS21] 4.3.3: the arguments' slots and the return kind

(defun desc-slots (u)
  "the slots of the arguments of the method descriptor in the Utf8 entry U"
  (declare (type u32 u))
  (let* ((p (+ (cpo u) 3)) (end (+ p (cf16 (+ (cpo u) 1)))) (i (+ p 1)) (n 0))
    (declare (type u32 p end i n))
    (loop (when (or (>= i end) (= (cf8 i) 41)) (return n))           ; )
          (let ((c (cf8 i)))
            (cond ((or (= c 74) (= c 68)) (setq n (+ n 2) i (+ i 1)))  ; J D
                  (t (loop (if (= (cf8 i) 91) (setq i (+ i 1)) (return)))  ; [
                     (if (= (cf8 i) 76)                                ; L...;
                         (loop (setq i (+ i 1)) (when (or (>= i end) (= (cf8 (- i 1)) 59)) (return)))
                         (setq i (+ i 1)))
                     (setq n (+ n 1))))))))

(defun desc-ret (u)
  "the return kind (+RET-...+) of the method descriptor in the Utf8 entry U"
  (declare (type u32 u))
  (let* ((p (+ (cpo u) 3)) (end (+ p (cf16 (+ (cpo u) 1)))) (i p))
    (declare (type u32 p end i))
    (loop (when (or (>= i end) (= (cf8 i) 41)) (return)) (setq i (+ i 1)))
    (case (if (< (+ i 1) end) (cf8 (+ i 1)) 86)
      (86 +ret-void+) (73 +ret-int+) ((74 68) +ret-wide+) (90 +ret-boolean+) (66 +ret-byte+)
      (67 +ret-char+) (83 +ret-short+) (t +ret-one+))))

;;; loading [JVMS21] 5.3 and linking 5.4

(defun rt-pool ()
  "the run-time constant pool: numbers now, the symbolic references 0 until resolved"
  (let* ((n (ixw jclass-ix-cpcount)) (rcp (rt-alloc (* 8 n))) (i 1))
    (declare (type u32 n rcp i))
    (when (= rcp 0) (return-from rt-pool 0))
    (loop (when (>= i n) (return rcp))
          (let ((p (cpo i)))
            (when (/= p 0)
              (let ((tag (cf8 p)))
                (mem-write 32 (+ rcp (* 8 i)) tag)
                (cond ((or (= tag +cp-integer+) (= tag +cp-float+))
                       (mem-write 32 (+ rcp (* 8 i) 4) (cf32 (+ p 1))))
                      ((or (= tag +cp-long+) (= tag +cp-double+))
                       (mem-write 32 (+ rcp (* 8 i) 4) (cf32 (+ p 1)))
                       (mem-write 32 (+ rcp (* 8 i) 12) (cf32 (+ p 5))))))))
          (setq i (+ i 1)))))

(defun rt-fields-link (base)
  "the field records; the instance fields after BASE bytes -> the instance's bytes"
  (let* ((n (ixw jclass-ix-nfields)) (recs (rt-alloc (max 8 (* n +field-record+)))) (off base) (k 0))
    (declare (type u32 n recs off k))
    (setq *rt-fields* recs *rt-nfields* n)
    (loop (when (>= k n) (return (logand (+ off 7) #xFFFFFFF8)))
          (let* ((f (+ (ixw jclass-ix-fields) (* k jclass-field-size)))
                 (r (+ recs (* k +field-record+)))
                 (kind (cf8 (+ (cpo (mem-read 32 (+ f jclass-f-desc))) 3)))
                 (wide (or (= kind 74) (= kind 68))))
            (mem-write 32 (+ r +field-kind+) kind)
            (mem-write 32 (+ r +field-class+) *rt-class*)
            (if (logtest (mem-read 32 (+ f jclass-f-access)) +acc-static+)
                (let ((a (rt-alloc 8)) (cv (mem-read 32 (+ f jclass-f-const))))
                  (mem-write 32 (+ r +field-where+) a)
                  ;; a ConstantValue [JVMS21] 4.7.2: a number's bits (a String's: a gap)
                  (when (/= cv 0)
                    (let ((p (cpo cv)))
                      (cond (wide (mem-write 32 a (cf32 (+ p 1))) (mem-write 32 (+ a 4) (cf32 (+ p 5))))
                            ((= kind 66) (mem-write 8 a (cf32 (+ p 1))))
                            ((= kind 90) (mem-write 8 a (cf32 (+ p 1))))
                            ((or (= kind 67) (= kind 83)) (mem-write 16 a (cf32 (+ p 1))))
                            ((/= (cf8 p) +cp-string+) (mem-write 32 a (cf32 (+ p 1))))))))
                (progn (when wide (setq off (logand (+ off 7) #xFFFFFFF8)))
                       (mem-write 32 (+ r +field-where+) off)
                       (setq off (+ off (if wide 8 4))))))
          (setq k (+ k 1)))))

(defun rt-virtual-p (f)
  "T when the class file's method F has a vtable entry: not static, not private, not <init>"
  (declare (type u32 f))
  (and (not (logtest (mem-read 32 (+ f jclass-m-access)) #x000A))
       (/= (cf8 (+ (cpo (mem-read 32 (+ f jclass-m-name))) 3)) 60)))

(defun rt-methods-link ()
  "the method records, their exception tables and the vtable -> 1, or 0 (stopped)"
  (let* ((n (ixw jclass-ix-nmethods)) (recs (rt-alloc (max 8 (* n +method-record+)))) (nv 0) (k 0))
    (declare (type u32 n recs nv k))
    (setq *rt-methods* recs *rt-nmethods* n)
    (dotimes (j n) (when (rt-virtual-p (+ (ixw jclass-ix-methods) (* j jclass-method-size))) (setq nv (+ nv 1))))
    (let ((vt (rt-alloc (max 4 (* 4 nv)))))
      (when (or (= recs 0) (= vt 0)) (return-from rt-methods-link 0))
      (mem-write 32 (+ *rt-class* +class-vtable+) vt)
      (mem-write 32 (+ *rt-class* +class-nvtable+) nv)
      (setq nv 0)
      (loop (when (>= k n) (return 1))
            (let* ((f (+ (ixw jclass-ix-methods) (* k jclass-method-size)))
                   (r (+ recs (* k +method-record+)))
                   (acc (mem-read 32 (+ f jclass-m-access)))
                   (desc (mem-read 32 (+ f jclass-m-desc)))
                   (nx (mem-read 32 (+ f jclass-m-nxtab)))
                   (xt (rt-alloc (max 8 (* 16 nx)))))
              (when (utf8-is (mem-read 32 (+ f jclass-m-name)) "<clinit>")
                (return-from rt-methods-link (stop +rt-clinit+ k)))
              (when (= xt 0) (return-from rt-methods-link 0))
              (when (/= (mem-read 32 (+ f jclass-m-hascode)) 0)
                (mem-write 32 (+ r +method-code+) (+ +rt-cf+ (mem-read 32 (+ f jclass-m-code)))))
              (mem-write 32 (+ r +method-locals+) (mem-read 32 (+ f jclass-m-maxlocals)))
              (mem-write 32 (+ r +method-stack+) (mem-read 32 (+ f jclass-m-maxstack)))
              (mem-write 32 (+ r +method-args+) (+ (desc-slots desc) (if (logtest acc +acc-static+) 0 1)))
              (mem-write 32 (+ r +method-flags+) acc)
              (mem-write 32 (+ r +method-class+) *rt-class*)
              (if (rt-virtual-p f)
                  (progn (mem-write 32 (+ r +method-index+) nv)
                         (mem-write 32 (+ vt (* 4 nv)) r)
                         (setq nv (+ nv 1)))
                  (mem-write 32 (+ r +method-index+) #xFFFFFFFF))
              ;; the exception table, its catch types resolved now ([JVMS21] 4.7.3: a gap, eager)
              (dotimes (j nx)
                (let ((e (+ +rt-cf+ (mem-read 32 (+ f jclass-m-xtab)) (* 8 j))) (x (+ xt (* 16 j))))
                  (mem-write 32 x (ju16 e 0))
                  (mem-write 32 (+ x 4) (ju16 e 2))
                  (mem-write 32 (+ x 8) (ju16 e 4))
                  (unless (= (ju16 e 6) 0)
                    (let ((c (rt-class-named (cp-ref (ju16 e 6)))))
                      (when (= c 0) (return-from rt-methods-link 0))
                      (mem-write 32 (+ x 12) c)))))
              (mem-write 32 (+ r +method-xtab+) xt)
              (mem-write 32 (+ r +method-nxtab+) nx)
              (mem-write 32 (+ r +method-ret+) (desc-ret desc)))
            (setq k (+ k 1))))))

(defun rt-load (size max-major)
  "load and link the class file of SIZE bytes at +RT-CF+, for a model of
   MAX-MAJOR -> 1, or 0 (stopped)"
  (declare (type u32 size max-major))
  (setq *rt-stop* +rt-ok+ *rt-arg* 0 *rt-top* +rt-records+ *rt-size* size)
  (make-builtins)
  (let ((r (jclass-parse +rt-cf+ size +rt-ix+ +rt-ix-room+)))
    (cond ((/= r fmt-ok) (stop +rt-format+ (wrap 32 r)))
          ((> (ixw jclass-ix-major) max-major) (stop +rt-version+ (ixw jclass-ix-major)))
          (t
           (setq *rt-rcp* (rt-pool))
           (let ((super (if (= (ixw jclass-ix-super) 0) 0 (rt-class-named (cp-ref (ixw jclass-ix-super))))))
             (when (or (= *rt-rcp* 0) (= super 0)) (return-from rt-load 0))
             (setq *rt-class* (rt-class super 0 (ixw jclass-ix-access) *rt-rcp*))
             (when (= *rt-class* 0) (return-from rt-load 0))
             (mem-write 32 (+ *rt-class* +class-size+) (rt-fields-link (mem-read 32 (+ super +class-size+))))
             (rt-methods-link))))))

;; the method of the loaded class named by the Utf8 entries NAME and DESC, or 0
(defun rt-method-named (name desc)
  (declare (type u32 name desc))
  (dotimes (k *rt-nmethods*)
    (let ((f (+ (ixw jclass-ix-methods) (* k jclass-method-size))))
      (when (and (utf8-eq name (mem-read 32 (+ f jclass-m-name))) (utf8-eq desc (mem-read 32 (+ f jclass-m-desc))))
        (return-from rt-method-named (+ *rt-methods* (* k +method-record+))))))
  0)

(defun rt-start (cpu)
  "CPU at the first instruction of the loaded class's main([Ljava/lang/String;)V,
   its argument null -> 1, or 0 (stopped)"
  (declare (type jvm cpu))
  (let ((m 0) (k 0))
    (declare (type u32 m k))
    (loop (when (>= k *rt-nmethods*) (return))
          (let ((f (+ (ixw jclass-ix-methods) (* k jclass-method-size))))
            (when (and (utf8-is (mem-read 32 (+ f jclass-m-name)) "main")
                       (utf8-is (mem-read 32 (+ f jclass-m-desc)) "([Ljava/lang/String;)V")
                       (= (logand (mem-read 32 (+ f jclass-m-access)) #x0009) #x0009))
              (setq m (+ *rt-methods* (* k +method-record+)))))
          (setq k (+ k 1)))
    (if (= m 0)
        (stop +rt-no-main+ 0)
        (let ((locals (mem-read 32 (+ m +method-locals+))))
          (dotimes (i (+ locals +link-slots+)) (setf (aref (jvm-slots cpu) i) 0))
          (setf (jvm-lp cpu) 0 (jvm-fl cpu) locals (jvm-sp cpu) (+ locals +link-slots+) (jvm-depth cpu) 0
                (jvm-pc cpu) (mem-read 32 (+ m +method-code+)) (jvm-npc cpu) (mem-read 32 (+ m +method-code+))
                (jvm-cb cpu) (mem-read 32 (+ m +method-code+)) (jvm-cp cpu) *rt-rcp* (jvm-mth cpu) m
                (jvm-heap cpu) +rt-heap+ (jvm-hend cpu) +rt-heap-end+ (jvm-tid cpu) 1
                (jvm-exc cpu) 0 (jvm-xarg cpu) 0 (jvm-halt cpu) +halt-run+)
          (set-xcls cpu)
          (dotimes (i 16) (setf (aref (jvm-pcls cpu) i) 0))
          ;; the primitive arrays' classes, by atype [JVMS21] 6.5.newarray
          (dotimes (i 8)
            (let ((c (rt-class (aref *rt-classes* 0) 16 0 0)))
              (when (= c 0) (return-from rt-start 0))
              (mem-write 32 (+ c +class-elem+) (+ i 4))
              (setf (aref (jvm-pcls cpu) (+ i 4)) c)))
          (rt-system cpu)))))
