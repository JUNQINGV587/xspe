;;;; mem.lisp - semantics of SPIR-V's memory, atomic and barrier instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Pointers. A pointer type is (:ptr CLASS T): CLASS the storage class as a
;;;; keyword (:storage-buffer :workgroup :function :private :uniform
;;;; :push-constant), T the pointee. A pointer's value is the byte offset of
;;;; its object in CLASS's memory, 32 bits: SPIR-V's logical pointers have no
;;;; bits, so this is the description's own model, which the matcher needs to
;;;; see an address as arithmetic. Each class is its own memory: an offset in
;;;; one never names a byte of another.
;;;;
;;;; Layout. An object's bytes are its scalars' at the offsets of the type's
;;;; packed layout: an array or a vector of T at a stride of T's size, a
;;;; struct's members one after the other, a scalar's bytes little-endian.
;;;; This is the layout [VKSPEC]'s "Offset and Stride Assignment" gives a
;;;; type of 32-bit scalars and arrays of them, the only types the step 9
;;;; translator puts in memory (the storage-buffer window of the guest's
;;;; memory, a uint run-time array: step 9's Q9 (a)). A type whose Offset or
;;;; ArrayStride decorations differ from the packed layout is not described.
;;;;
;;;; Run-time vocabulary (sem.lisp): (spv-space-read class w addr) is the
;;;; W-bit little-endian value at byte offset ADDR of CLASS's memory,
;;;; (spv-space-write class w addr v) writes one, (spv-variable class bytes)
;;;; is the offset of a new variable's bytes, (spv-barrier) a control barrier.
;;;; They stay as calls in an instantiated tree, so that the matcher sees them.
;;;; The reference evaluator keeps each class's bytes in a table, and the
;;;; storage-buffer window's are the guest's flat memory (the core's MEM-READ,
;;;; MEM-WRITE of bytes): what the window shows.
;;;;
;;;; One invocation. A body is one invocation's view: an atomic operation is
;;;; its read and its write, a barrier does nothing. What other invocations
;;;; see between the two (the memory model, scopes and memory semantics) is
;;;; not described; the scope and semantics operands are not values
;;;; (SPV-NONVALUE-KIND-P).

(in-package :isa.spirv)

;;; ---- run-time vocabulary (the reference) -------------------------------------

(defvar *spv-space-bytes* (make-hash-table :test 'equal)
  "the reference's bytes of the classes other than the storage-buffer window: (class . offset) -> byte")
(defvar *spv-variable-next* (make-hash-table :test 'eq)
  "the reference's next free offset of each class (SPV-VARIABLE)")

(defun spv-space-byte (class a)
  (if (eq class :storage-buffer)
      (mem-read 8 a)
      (gethash (cons class a) *spv-space-bytes* 0)))

(defun spv-space-read (class w a)
  "the W-bit little-endian value at byte offset A of CLASS's memory"
  (let ((v 0))
    (dotimes (i (floor w 8) v)
      (setq v (logior v (ash (spv-space-byte class (wrap 32 (+ a i))) (* 8 i)))))))

(defun spv-space-write (class w a v)
  "write V's low W bits little-endian at byte offset A of CLASS's memory"
  (dotimes (i (floor w 8) nil)
    (let ((b (ldb (byte 8 (* 8 i)) v)) (ai (wrap 32 (+ a i))))
      (if (eq class :storage-buffer)
          (mem-write 8 ai b)
          (setf (gethash (cons class ai) *spv-space-bytes*) b)))))

(defun spv-variable (class bytes)
  "the offset of a new variable of BYTES bytes in CLASS's memory, past every earlier one (4-aligned)"
  (let ((a (gethash class *spv-variable-next* 0)))
    (setf (gethash class *spv-variable-next*) (* 4 (ceiling (+ a bytes) 4)))
    a))

(defun spv-barrier ()
  "OpControlBarrier for one invocation: nothing"
  nil)

;;; ---- compile time: layouts and accesses ---------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun spv-ptr-parts (ty)
    "-> the class and the pointee of the pointer type TY"
    (let ((ty (spv-type ty)))
      (unless (eq (car ty) :ptr) (error "not a pointer type: ~S" ty))
      (values (second ty) (third ty))))

  (defun spv-size (ty)
    "the bytes of TY in the packed layout (header); a run-time array has no size"
    (let ((ty (spv-type ty)))
      (ecase (car ty)
        ((:int :float) (let ((w (cadr ty)))
                         (unless (member w '(8 16 32 64)) (error "a ~D-bit scalar in memory" w))
                         (floor w 8)))
        (:bool (error "a bool in memory is not described: it has no layout"))
        ((:vec :array) (when (= (cadr ty) 0) (error "a run-time array has no size: ~S" ty))
         (* (cadr ty) (spv-size (caddr ty))))
        (:struct (reduce #'+ (mapcar #'spv-size (cdr ty)) :initial-value 0)))))

  (defun spv-access-form (ty addr fn)
    "the form of an access to an object of TY at byte offset ADDR, from
     FN (scalar-bits form) over each scalar: the scalars' forms in the
     value's order (constituent 0 first)"
    (let ((ty (spv-type ty)))
      (case (car ty)
        ((:int :float) (list (funcall fn (cadr ty) addr)))
        ((:vec :array :struct)
         (let ((off 0))
           (loop for e in (spv-elems ty)
                 append (prog1 (spv-access-form e (if (= off 0) addr `(wrap 32 (+ ,addr ,off))) fn)
                          (incf off (spv-size e))))))
        (t (error "an access to ~S is not described" ty)))))

  (defun spv-scalars (ty)
    "the scalar types of TY in the value's order"
    (let ((ty (spv-type ty)))
      (if (member (car ty) '(:int :float)) (list ty) (mapcan #'spv-scalars (spv-elems ty)))))

  (defun spv-load-form (class ty addr)
    (spv-concat-form (spv-scalars ty)
                     (spv-access-form ty addr (lambda (w a) `(spv-space-read ,class ,w ,a)))))

  (defun spv-store-form (class ty addr value)
    "the writes of VALUE (of TY) at ADDR: each scalar its own"
    (let* ((scalars (spv-scalars ty))
           (pos (reduce #'+ (mapcar #'spv-type-bits scalars) :initial-value 0)))
      `(progn
         ,@(spv-access-form ty addr
                            (lambda (w a)
                              (decf pos w)
                              `(spv-space-write ,class ,w ,a ,(if (= (length scalars) 1) value
                                                                  (spv-field-form value pos w)))))
         nil)))

  (defun spv-chain-form (ty base index-types lits)
    "the offset OpAccessChain's indexes lead to from BASE into TY: an array
     or vector index (signed, [SPIRV]'s Indexes) times the element's size, a
     struct member the sizes of the members before it; LITS gives each
     index's constant value, or nil where it is a value (a struct member's
     must be a constant)"
    (let ((ty (spv-type ty)) (terms nil))
      (loop for ity in index-types for i from 0
            for c = (nth i lits)
            do (ecase (car ty)
                 ((:vec :array)
                  (let ((e (caddr ty)) (x (spv-operand-var i)) (w (spv-type-bits ity)))
                    (push (if c (* (spv-size e) c) `(* (sext ,w ,x) ,(spv-size e))) terms)
                    (setq ty (spv-type e))))
                 (:struct
                  (unless (integerp c) (error "OpAccessChain: a struct member index must be a constant"))
                  (push (reduce #'+ (mapcar #'spv-size (subseq (cdr ty) 0 c)) :initial-value 0) terms)
                  (setq ty (spv-type (nth c (cdr ty)))))))
      (values (let ((ts (remove 0 (nreverse terms))))
                (if ts `(wrap 32 (+ ,base ,@ts)) base))
              ty))))

;;; ---- the instructions ------------------------------------------------------------

(defspv OpVariable (storage-class initializer)
  "The offset of a new object of the result's pointee in its class's
   memory; with an initializer, its value stored there first."
  (:expand (rt ts lits)
    (declare (ignore lits))
    (multiple-value-bind (class pointee) (spv-ptr-parts rt)
      (if ts
          `(let ((p (spv-variable ,class ,(spv-size pointee))))
             ,(spv-store-form class pointee 'p 'initializer)
             p)
          `(spv-variable ,class ,(spv-size pointee))))))

(defspv OpAccessChain (base &rest indexes)
  "BASE's offset plus the offset of the element the indexes lead to. The
   operand types are BASE's pointer type, then the indexes'; LITS gives a
   constant index's value (a struct member's must be one), nil for an index
   that is a value."
  (:expand (rt ts lits)
    (multiple-value-bind (class pointee) (spv-ptr-parts (first ts))
      (multiple-value-bind (form reached) (spv-chain-form pointee 'base (rest ts) lits)
        (multiple-value-bind (rclass rpointee) (spv-ptr-parts rt)
          (unless (and (eq rclass class) (equal (spv-type rpointee) reached))
            (error "OpAccessChain: the result ~S is not a pointer to ~S in ~S" rt reached class)))
        form))))

(defspv OpLoad (pointer memory-access)
  "The value of the result's type at POINTER."
  (:expand (rt ts lits)
    (declare (ignore lits))
    (multiple-value-bind (class pointee) (spv-ptr-parts (first ts))
      (unless (equal (spv-type pointee) (spv-type rt))
        (error "OpLoad: ~S from a pointer to ~S" rt pointee))
      (spv-load-form class pointee 'pointer))))

(defspv OpStore (pointer object memory-access)
  "OBJECT written at POINTER; no result (the result type is void)."
  (:expand (rt ts lits)
    (declare (ignore rt lits))
    (multiple-value-bind (class pointee) (spv-ptr-parts (first ts))
      (spv-store-form class pointee 'pointer 'object))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun spv-atomic-form (rt ts new)
    "an atomic read-modify-write of the integer at the pointer (TS's first)
     for one invocation (header): the old value, NEW (a form over OLD and the
     operands) written"
    (multiple-value-bind (class pointee) (spv-ptr-parts (first ts))
      (unless (and (eq (car (spv-type pointee)) :int) (equal (spv-type pointee) (spv-type rt)))
        (error "an atomic operation of ~S on ~S" rt pointee))
      (let ((w (spv-type-bits rt)))
        `(let ((old (spv-space-read ,class ,w pointer)))
           (spv-space-write ,class ,w pointer ,(subst w 'w new))
           old)))))

(defmacro def-spv-atomic (op new &optional doc)
  `(defspv ,op (pointer memory semantics value)
     ,@(and doc (list doc))
     (:expand (rt ts lits) (declare (ignore lits)) (spv-atomic-form rt ts ',new))))

(def-spv-atomic OpAtomicIAdd (wrap w (+ old value)) "The old value; the sum written.")
(def-spv-atomic OpAtomicISub (wrap w (- old value)) "The old value; the difference written.")
(def-spv-atomic OpAtomicSMin (if (< (sext w value) (sext w old)) value old) "The old value; the signed minimum written.")
(def-spv-atomic OpAtomicUMin (if (< value old) value old) "The old value; the unsigned minimum written.")
(def-spv-atomic OpAtomicSMax (if (> (sext w value) (sext w old)) value old) "The old value; the signed maximum written.")
(def-spv-atomic OpAtomicUMax (if (> value old) value old) "The old value; the unsigned maximum written.")
(def-spv-atomic OpAtomicAnd (logand old value) "The old value; the AND written.")
(def-spv-atomic OpAtomicOr (logior old value) "The old value; the OR written.")
(def-spv-atomic OpAtomicXor (logxor old value) "The old value; the XOR written.")
(def-spv-atomic OpAtomicExchange value "The old value; VALUE written.")

(defspv OpAtomicCompareExchange (pointer memory sem-equal sem-unequal value comparator)
  "The old value; VALUE written when the old value equals COMPARATOR. Else
   [SPIRV]'s operation stores nothing, and one invocation cannot tell that
   from the old value written again, which is the form here."
  (:expand (rt ts lits)
    (declare (ignore lits))
    (spv-atomic-form rt ts '(if (= old comparator) value old))))

(defspv OpAtomicLoad (pointer memory semantics)
  "The value at POINTER."
  (:expand (rt ts lits)
    (declare (ignore lits))
    (multiple-value-bind (class pointee) (spv-ptr-parts (first ts))
      (unless (equal (spv-type pointee) (spv-type rt)) (error "OpAtomicLoad: ~S from ~S" rt pointee))
      `(spv-space-read ,class ,(spv-type-bits rt) pointer))))

(defspv OpAtomicStore (pointer memory semantics value)
  "VALUE written at POINTER; no result."
  (:expand (rt ts lits)
    (declare (ignore rt lits))
    (multiple-value-bind (class pointee) (spv-ptr-parts (first ts))
      `(progn (spv-space-write ,class ,(spv-type-bits pointee) pointer value) nil))))

(defspv OpControlBarrier (execution memory semantics)
  "For one invocation, nothing (header); no result."
  (:expand (rt ts lits)
    (declare (ignore rt ts lits))
    '(spv-barrier)))
