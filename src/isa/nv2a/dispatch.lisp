;;;; dispatch.lisp - KELVIN-METHOD: one Kelvin method write, generated from the method table.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every write stores the value in its register, then runs the method's body
;;;; (DEFMETHOD-KEL) if it has one. A method of DEFINE-KEL-UNRUN is counted and
;;;; named one time; an address no method has is counted and said one time by
;;;; its address. Arrays of 32 elements or less get one clause for each element,
;;;; so each call has a constant index; larger ones a range test. Load this file
;;;; after every file that defines methods.

(in-package :isa.nv2a)

(defun kel-unknown (nv2a method)
  "a method address the Kelvin class has no method at ([ENVYTOOLS] nv20_3d.xml): counted, said once"
  (declare (type nv2a nv2a) (type u32 method))
  (setf (nv2a-refused nv2a) (wrap 64 (+ (nv2a-refused nv2a) 1)))
  (let ((k (logand (ash method -2) 2047)))
    (when (= (aref (nv2a-said nv2a) k) 0)
      (setf (aref (nv2a-said nv2a) k) 1)
      (nv2a-say-hex "nv2a: Kelvin method 0x" method 4 " is not a method of the class: counted")))
  nil)

(defmacro define-kel-dispatch ()
  (let ((clauses nil) (ranges nil))
    (dolist (m *kel-methods*)
      (let ((call (cond ((kmi-fn m) nil)
                        ((kmi-unrun m) `(kel-refuse nv2a method ,(format nil "~A (not described)" (symbol-name (kmi-name m)))))
                        (t nil))))
        (cond ((kmi-fn m)
               (if (<= (kmi-count m) 32)
                   (dotimes (i (kmi-count m))
                     (push `(,(+ (kmi-base m) (* i (kmi-stride m))) (,(kmi-fn m) nv2a value ,i)) clauses))
                   (push `((and (>= method ,(kmi-base m)) (< method ,(+ (kmi-base m) (* (kmi-count m) (kmi-stride m))))
                                (= (logand method ,(- (kmi-stride m) 1)) 0))
                           (,(kmi-fn m) nv2a value (ash (- method ,(kmi-base m)) ,(- 1 (integer-length (kmi-stride m))))))
                         ranges)))
              (call
               (push `((and (>= method ,(kmi-base m)) (< method ,(+ (kmi-base m) (* (kmi-count m) (kmi-stride m))))
                            (= (logand (- method ,(kmi-base m)) ,(- (kmi-stride m) 1)) 0))
                       ,call)
                     ranges))
              (t
               ;; a plain register: stored, nothing more
               (push `((and (>= method ,(kmi-base m)) (< method ,(+ (kmi-base m) (* (kmi-count m) (kmi-stride m))))
                            (= (logand (- method ,(kmi-base m)) ,(- (kmi-stride m) 1)) 0))
                       nil)
                     ranges)))))
    `(defun kelvin-method (nv2a method value)
       "write VALUE to Kelvin METHOD (a byte address, a multiple of 4 below #x2000)"
       (declare (type nv2a nv2a) (type u32 method value))
       (setf (aref (nv2a-kelvin nv2a) (logand (ash method -2) 2047)) value)
       (setf (nv2a-methods nv2a) (wrap 64 (+ (nv2a-methods nv2a) 1)))
       (case method
         ,@(nreverse clauses)
         (otherwise
          (cond ,@(nreverse ranges)
                (t (kel-unknown nv2a method)))))
       nil)))

(define-kel-dispatch)
