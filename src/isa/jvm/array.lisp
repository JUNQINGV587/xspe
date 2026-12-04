;;;; array.lisp - the JVM's heap and arrays: newarray, anewarray, multianewarray, the loads, the stores, arraylength.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The object model is state.lisp's. An array is a header of 16 bytes
;;;; (its klass, the monitor, its length at +12) and its elements from +16,
;;;; each of the size of its kind: boolean and byte 1, char and short 2,
;;;; int, float and a reference 4, long and double 8 bytes, big-endian.
;;;;
;;;; THE HEAP: objects are taken in order from heap up to hend, each
;;;; rounded up to 8 bytes, its bytes zeroed ("initialized to the default
;;;; initial value", [JVMS21] 6.5.newarray; 2.3, 2.4: 0, 0.0, false, null
;;;; are all-zero words). No collector is described: a heap that is full
;;;; is refused (+REFUSE-NO-HEAP+), not an OutOfMemoryError, which a JVM
;;;; throws only when its collector cannot make room. A gap, named in
;;;; README.md.
;;;;
;;;; The run-time exceptions, in the order of each instruction's page: a
;;;; null arrayref NullPointerException (:null-pointer); an index not in
;;;; [0, length) ArrayIndexOutOfBoundsException (:bound: the index read
;;;; unsigned is not below the length, which is below 2^31); a negative
;;;; count NegativeArraySizeException (:negative-size); aastore of a value
;;;; whose class is not assignable to the component ArrayStoreException
;;;; (:array-store).

(in-package :isa.jvm)

;;; the heap
(defmacro round8 (n) `(logand (+ ,n 7) #xFFFFFFFFFFFFFFF8))
(defmacro heap-full-p (bytes) `(> (+ (reg heap) ,bytes) (reg hend)))

;; a new object of BYTES (a multiple of 8, the header included) with KLASS and
;; LENGTH, its other bytes zero: -> its address; the caller checked the room
(defmacro heap-new (bytes klass length)
  (let ((a (gensym "A")) (n (gensym "N")) (i (gensym "I")))
    `(let ((,a (reg heap)) (,n ,bytes))
       (set-reg heap (wrap 32 (+ ,a ,n)))
       (set-mem 32 (+ ,a +obj-klass+) ,klass)
       (set-mem 32 (+ ,a +obj-owner+) 0)
       (set-mem 32 (+ ,a +obj-count+) 0)
       (set-mem 32 (+ ,a +obj-length+) ,length)
       (let ((,i +obj-header+))
         (declare (type (unsigned-byte 64) ,i))
         (loop (when (>= ,i ,n) (return))
               (set-mem 32 (+ ,a ,i) 0)
               (setq ,i (+ ,i 4))))
       ,a)))

;;; the element sizes: log2 of the bytes of an atype ([JVMS21] table
;;; 6.5.newarray-A), and of an array class's elements (a reference: 4)
(defmacro atype-shift (atype)
  `(case ,atype ((4 8) 0) ((5 9) 1) ((6 10) 2) (t 3)))
(defmacro atype-p (atype) `(and (>= ,atype +t-boolean+) (<= ,atype +t-long+)))
(defmacro array-bytes (n shift) `(round8 (+ +obj-header+ (ash ,n ,shift))))
(defmacro elem-shift (cls)
  `(let ((e (mem 32 (+ ,cls +class-elem+)))) (if (atype-p e) (atype-shift e) 2)))

;;; the class an object stands for: a primitive array's klass is its atype,
;;; whose class record the runtime gives in pcls (0 until it does)
(defmacro object-class (ref)
  `(let ((k (mem 32 (+ ,ref +obj-klass+)))) (if (< k 16) (aref (jvm-pcls cpu) k) k)))

;; 1 when class S is class T or has T among its supertypes ([JVMS21]
;; 6.5.checkcast's rules, which the runtime's supertype list holds:
;; the superclasses, the interfaces, and for an array class the classes
;; its covariance gives)
(defun jvm-assignable (s tc)
  (declare (type (unsigned-byte 32) s tc))
  (with-isa (jvm)
    (if (= s tc) 1
        (let ((p (mem 32 (+ s +class-supers+))) (n (mem 32 (+ s +class-nsupers+))) (r 0) (k 0))
          (declare (type (unsigned-byte 32) k r))
          (loop (when (>= k n) (return))
                (when (= (mem 32 (+ p (* 4 k))) tc) (setq r 1) (return))
                (setq k (+ k 1)))
          r))))

;;; element access
(defmacro elem-addr (a i shift) `(+ ,a +obj-header+ (ash ,i ,shift)))
(defmacro bad-index-p (a i) `(>= ,i (mem 32 (+ ,a +obj-length+))))
(defmacro array-traps (a i) `(:trap ((= ,a 0) :null-pointer) ((bad-index-p ,a ,i) :bound)))

(defmacro defaload (name shift form)
  `(defjvm ,name (a i) ,(macroexpand-1 `(array-traps a i))
     (let ((x (mem ,(ash 8 shift) (elem-addr a i ,shift)))) ,form)))
(defmacro defastore (name shift form)
  `(defjvm ,name (a i v) ,(macroexpand-1 `(array-traps a i))
     (set-mem ,(ash 8 shift) (elem-addr a i ,shift) ,form)))

(defaload iaload 2 x)
(defaload laload 3 x)
(defaload faload 2 x)
(defaload daload 3 x)
(defaload aaload 2 x)
;; "the byte value ... is sign-extended to an int": byte and boolean arrays
(defaload baload 0 (wrap 32 (sext 8 x)))
(defaload caload 1 x)                                  ; zero-extended
(defaload saload 1 (wrap 32 (sext 16 x)))

(defastore iastore 2 v)
(defastore lastore 3 v)
(defastore fastore 2 v)
(defastore dastore 3 v)
;; [JVMS9] 6.5.bastore: into a boolean array, bit 0 of the value; before
;; it the low 8 bits whatever the array (model.lisp :bool-narrow)
(defastore bastore 0 (feature-case
                       (:bool-narrow (if (= (mem 32 (+ a +obj-klass+)) +t-boolean+) (logand v 1) (wrap 8 v)))
                       (t (wrap 8 v))))
(defastore castore 1 (wrap 16 v))
(defastore sastore 1 (wrap 16 v))

;; aastore: null may be stored in any array; another value's class must be
;; assignable to the component's [JVMS21] 6.5.aastore. A primitive
;; array's class not given by the runtime is refused
(defjvm aastore (a i v)
  (:trap ((= a 0) :null-pointer) ((bad-index-p a i) :bound)
         ((and (/= v 0) (= (object-class v) 0)) :refused :address +refuse-no-class+)
         ((and (/= v 0) (= (jvm-assignable (object-class v) (mem 32 (+ (object-class a) +class-elem+))) 0))
          :array-store))
  (set-mem 32 (elem-addr a i 2) v))

(defjvm arraylength (a) (:trap ((= a 0) :null-pointer)) (mem 32 (+ a +obj-length+)))

;;; creation
;; newarray: atype outside 4 .. 11 is no instruction (a static constraint
;; [JVMS21] 4.9.1, decoded as illegal here)
(defjvm newarray (n)
  (:trap ((not (atype-p atype)) :illegal)
         ((logbitp 31 n) :negative-size)
         ((heap-full-p (array-bytes n (atype-shift atype))) :refused :address +refuse-no-heap+))
  (heap-new (array-bytes n (atype-shift atype)) atype n))

;; anewarray: the RCP entry is the component class (resolved by the
;; runtime), its +CLASS-ARRAYOF+ the array class (made by the runtime)
(defmacro rcp-value (i) `(mem 32 (+ (reg cp) (* 8 ,i) 4)))
(defmacro rcp-tag (i) `(mem 32 (+ (reg cp) (* 8 ,i))))

(defjvm anewarray (n)
  (:trap ((logbitp 31 n) :negative-size)
         ((or (= (rcp-value index) 0) (= (mem 32 (+ (rcp-value index) +class-arrayof+)) 0))
          :unresolved :address index)
         ((heap-full-p (array-bytes n 2)) :refused :address +refuse-no-heap+))
  (heap-new (array-bytes n 2) (mem 32 (+ (rcp-value index) +class-arrayof+)) n))

;; multianewarray: the RCP entry is an array class of at least DIMS
;; dimensions; the counts are the DIMS slots below the top, the first
;; dimension's deepest. Arrays are made "only to the extent" of the counts:
;; a count of 0 makes no deeper level ([JVMS21] 6.5.multianewarray). The
;; room of every level is checked before any is made.
(defun jvm-multi-bytes (cpu cls dims base)
  "the bytes of the arrays a multianewarray makes"
  (declare (type jvm cpu) (type (unsigned-byte 32) cls dims base))
  (with-isa (jvm)
    (let ((total 0) (count 1) (c cls) (k 0))
      (declare (type (unsigned-byte 64) total count) (type (unsigned-byte 32) c k))
      (loop (when (or (>= k dims) (= count 0)) (return))
            (let ((n (reg slot (wrap 16 (+ base k)))))
              (setq total (+ total (* count (if (< (+ k 1) dims) (array-bytes n 2) (array-bytes n (elem-shift c)))))
                    count (* count n)
                    c (mem 32 (+ c +class-elem+))
                    k (+ k 1))
              (when (> total #xFFFFFFFF) (return))))
      (min total #x100000000))))

(defun jvm-multi-new (cpu cls k dims base)
  "the array of level K of a multianewarray of class CLS"
  (declare (type jvm cpu) (type (unsigned-byte 32) cls k dims base))
  (with-isa (jvm)
    (let* ((n (reg slot (wrap 16 (+ base k))))
           (a (heap-new (if (< (+ k 1) dims) (array-bytes n 2) (array-bytes n (elem-shift cls))) cls n)))
      (when (< (+ k 1) dims)
        (dotimes (i n)
          (set-mem 32 (elem-addr a i 2) (jvm-multi-new cpu (mem 32 (+ cls +class-elem+)) (+ k 1) dims base))))
      a)))

(defmacro some-negative (dims)
  `(let ((r nil))
     (dotimes (k ,dims) (when (logbitp 31 (stack-u32 (- k ,dims))) (setq r t)))
     r))

(defjvm multianewarray ()
  (:trap ((= (rcp-value index) 0) :unresolved :address index)
         ((some-negative dims) :negative-size)
         ((heap-full-p (jvm-multi-bytes cpu (rcp-value index) dims (wrap 16 (- (reg sp) dims))))
          :refused :address +refuse-no-heap+))
  (let ((a (jvm-multi-new cpu (rcp-value index) 0 dims (wrap 16 (- (reg sp) dims)))))
    (set-stack-u32 (- dims) a)
    (move-sp (- 1 dims))))
