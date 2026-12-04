;;;; rt.lisp - the virtual machine at work: resolution, the natives' calls, the run loop, the report.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The instructions stop at what they leave to the virtual machine
;;;; around them (src/isa/jvm/README.md): :unresolved, a constant pool
;;;; entry still 0, which RT-RESOLVE fills ([JVMS21] 5.4.3) before the
;;;; instruction runs again; :native, a native method, which RT-NATIVE
;;;; has the HLE run in the place of the invoke ([JVMS21] 2.5.6,
;;;; 6.5.invokevirtual "Native methods"). A reference to the class library
;;;; goes to the HLE's hooks (link.lisp); without the HLE it stops the run.

(in-package :sys.jvm)

;;; resolution [JVMS21] 5.4.3

(defun rt-field (i)
  "the field record of the Fieldref I, or 0 (stopped)"
  (declare (type u32 i))
  (let* ((cn (cp-ref (cp-ref i))) (nat (cp-ref2 i)) (name (cp-ref nat)) (desc (cp-ref2 nat))
         (h (hle-field i cn name desc)))
    (if (/= h 0)
        h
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
         (h (hle-method i cn name desc)))
    (if (/= h 0)
        h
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
                  ((= tag +cp-string+) (hle-string cpu (cp-ref i)))
                  ((= tag +cp-fieldref+) (rt-field i))
                  ((or (= tag +cp-methodref+) (= tag +cp-imethodref+)) (rt-method i))
                  (t (stop +rt-cp-kind+ i)))))
    (declare (type u32 tag v))
    (if (= v 0) 0 (progn (mem-write 32 (+ e 4) v) 1))))

(defun rt-native (cpu m)
  "the HLE runs the native method M in the place of the invoke at pc -> 1, or 0 (stopped)"
  (declare (type jvm cpu) (type u32 m))
  (if (= (hle-native cpu m) 0)
      0
      ;; the invoke done: its arguments taken, pc past it ([JVMS21] 6.5.invokeinterface is 5 bytes)
      (let ((base (logand (- (jvm-sp cpu) (mem-read 32 (+ m +method-args+))) #xFFFF))
            (pc (+ (jvm-pc cpu) (if (= (mem-read 8 (jvm-pc cpu)) #xB9) 5 3))))
        (setf (jvm-sp cpu) base (jvm-pc cpu) pc (jvm-npc cpu) pc (jvm-exc cpu) 0 (jvm-xarg cpu) 0)
        1)))

;;; the run

;; (rt-slice model cpu n): run CPU with MODEL's instructions for at most N
;; instructions, the runtime taking the stop it ends at -> the
;; instructions run
(defmacro rt-slice (model cpu n)
  `(let ((k (jvm-run ,model ,cpu ,n)) (x (jvm-exc ,cpu)) (a (jvm-xarg ,cpu)))
     (cond ((= x 0) nil)
           ((= x +exc-unresolved+) (when (= (rt-resolve ,cpu a) 1) (setf (jvm-exc ,cpu) 0 (jvm-xarg ,cpu) 0)))
           ((= x +exc-native+) (rt-native ,cpu a))
           ((= x +exc-refused+) (stop +rt-refused+ a))
           ((= x +exc-illegal+) (stop +rt-illegal+ (jvm-pc ,cpu)))
           (t (stop +rt-pending+ x)))
     k))

;; T while CPU's thread runs and the runtime has not stopped
(defmacro rt-going-p (cpu) `(and (= *rt-stop* +rt-ok+) (= (jvm-halt ,cpu) +halt-run+)))

;; (rt-run model cpu budget): slices up to the thread's halt, a stop of
;; the runtime, or BUDGET instructions -> the instructions run
(defmacro rt-run (model cpu budget)
  `(let ((n 0))
     (declare (type u64 n))
     (loop
       (unless (rt-going-p ,cpu) (return))
       (when (>= n ,budget) (stop +rt-budget+ 0) (return))
       (setq n (+ n (rt-slice ,model ,cpu 1000000))))
     n))

(defun class-name-of (c)
  (declare (type u32 c))
  (cond ((= (hle-class-name c) 1) nil)
        ((and (/= c 0) (= c *rt-class*)) (utf8-print (cp-ref (ixw jclass-ix-this))))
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
  "after a run: print an uncaught exception, or why the runtime stopped"
  (declare (type jvm cpu))
  (cond ((= (jvm-halt cpu) +halt-uncaught+)
         (host-write-string "Exception in thread \"main\" ")
         (class-name-of (mem-read 32 (+ (jvm-xarg cpu) +obj-klass+)))
         (host-newline))
        ((/= *rt-stop* +rt-ok+)
         (host-write-string "jvm: stopped: ") (stop-name *rt-stop*)
         (host-write-string " ") (host-write-hex *rt-arg* 8)
         ;; a class's name (a Utf8 entry)
         (when (or (= *rt-stop* +rt-no-class+) (= *rt-stop* +rt-array-class+))
           (host-write-string " ") (utf8-print *rt-arg*))
         (host-newline)))
  nil)
