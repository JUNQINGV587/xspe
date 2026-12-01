;;;; gstruct.lisp - structs laid out in guest memory: fields, offsets, sizes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (define-guest-struct cell-fs-stat (:pack 4) (mode s32) (uid s32) ... (name u8 8))
;;;; records a layout in guest memory (big-endian, core's MEM-READ's default;
;;;; (:order :le) after the name, before :pack, for a little-endian guest's):
;;;; fields are aligned to their size (at most :pack), an optional count
;;;; makes an array. (guest-ref S F ea [i]), (guest-set S F ea v) /
;;;; (guest-set S F ea i v), (guest-offset S F) and (guest-sizeof S) expand
;;;; to plain mem-read/mem-write and constants.

(in-package :lib)

(eval-when (:compile-toplevel :load-toplevel :execute)
  ;; by name: a struct and its fields are the same in every package
  (defvar *guest-structs* (make-hash-table :test 'equal))
  (defvar *guest-struct-orders* (make-hash-table :test 'equal) "name -> :be or :le")

  (defun guest-order (struct) (gethash (symbol-name struct) *guest-struct-orders* :be))

  (defparameter *guest-int-types*
    '((u8 8 nil) (u16 16 nil) (u32 32 nil) (u64 64 nil)
      (s8 8 t) (s16 16 t) (s32 32 t) (s64 64 t)))

  (defun guest-field (struct field)
    (let ((s (or (gethash (symbol-name struct) *guest-structs*) (error "unknown guest struct ~S" struct))))
      (or (assoc field (cdr s) :test #'string=) (error "guest struct ~S has no field ~S" struct field))))

  (defun guest-type-bits (type)
    (let ((i (assoc type *guest-int-types*)))
      (unless i (error "guest field type ~S is not an integer type" type))
      (values (second i) (third i)))))

(defmacro define-guest-struct (name &rest fields)
  (let ((pack 8) (off 0) (out nil) (align 1) (order :be))
    (when (and (consp (car fields)) (eq (caar fields) :order))
      (setq order (cadr (pop fields))))
    (when (and (consp (car fields)) (eq (caar fields) :pack))
      (setq pack (cadr (pop fields))))
    (dolist (f fields)
      (destructuring-bind (fname type &optional (count 1)) f
        (let* ((size (floor (guest-type-bits type) 8)) (a (min size pack)))
          (setq off (* a (ceiling off a)) align (max align a))
          (push (list fname type off count) out)
          (incf off (* size count)))))
    (let ((total (* align (ceiling off align))))
      `(eval-when (:compile-toplevel :load-toplevel :execute)
         (setf (gethash ,(symbol-name name) *guest-structs*) (cons ,total ',(reverse out))
               (gethash ,(symbol-name name) *guest-struct-orders*) ,order)
         ',name))))

(defmacro guest-sizeof (struct)
  (car (or (gethash (symbol-name struct) *guest-structs*) (error "unknown guest struct ~S" struct))))

(defmacro guest-offset (struct field) (third (guest-field struct field)))

(defmacro guest-ref (struct field ea &optional (i 0))
  (destructuring-bind (fname type off count) (guest-field struct field)
    (declare (ignore fname count))
    (multiple-value-bind (bits signed) (guest-type-bits type)
      (let ((r `(mem-read ,bits (+ ,ea ,off ,@(unless (eql i 0) `((* ,i ,(floor bits 8)))))
                          ,(guest-order struct))))
        (if signed `(sext ,bits ,r) r)))))

(defmacro guest-set (struct field ea &rest i-and-value)
  (destructuring-bind (fname type off count) (guest-field struct field)
    (declare (ignore fname count))
    (let ((bits (guest-type-bits type))
          (i (if (cdr i-and-value) (first i-and-value) 0))
          (v (car (last i-and-value))))
      `(mem-write ,bits (+ ,ea ,off ,@(unless (eql i 0) `((* ,i ,(floor bits 8))))) ,v
                  ,(guest-order struct)))))
