;;;; vec.lisp - 128-bit vector values and their lanes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A vector register value is a v128, an (unsigned-byte 128). Lanes are
;;;; numbered big-endian, as both Cell manuals do: lane 0 of width w is the
;;;; most significant w bits. Lane-wise operations are written with VMAP or
;;;; VLANES: those are the canonical forms that ctil matches against host
;;;; vector operations (x86 SSE/AVX, SPIR-V vector ops), so write a lane-wise
;;;; operation with them rather than with hand-made shifts.

(in-package :lps3)

(deftype v128 () '(unsigned-byte 128))

;; lane i (0 = most significant) of width w of the v128 v
(defmacro lane (w v i)
  `(ldb (byte ,w (* ,w (- ,(1- (floor 128 w)) ,i))) ,v))

;; v with lane i of width w replaced by x (truncated to w bits)
(defmacro set-lane (w v i x)
  `(dpb ,x (byte ,w (* ,w (- ,(1- (floor 128 w)) ,i))) ,v))

;; (vlanes w (i) expr): the v128 whose lane i (width w) is (wrap w expr)
(defmacro vlanes (w (i) expr)
  `(logior ,@(loop for k below (floor 128 w)
                   collect `(ash (ldb (byte ,w 0) (let ((,i ,k)) (declare (ignorable ,i)) ,expr))
                                 ,(* w (- (floor 128 w) 1 k))))))

;; (vmap w (lambda (a b ...) expr) va vb ...): apply expr lane-wise; each
;; argument is bound to the lane value as (unsigned-byte w)
(defmacro vmap (w fn &rest vectors)
  (unless (and (consp fn) (eq (car fn) 'lambda))
    (error "VMAP wants a literal (lambda ...), got ~S" fn))
  (let ((vars (loop for v in vectors collect (gensym "V")))
        (i (gensym "I")))
    `(let ,(mapcar #'list vars vectors)
       (vlanes ,w (,i)
         (let ,(mapcar (lambda (p v) `(,p (lane ,w ,v ,i))) (cadr fn) vars)
           (declare (type (unsigned-byte ,w) ,@(cadr fn)))
           ,@(cddr fn))))))

;; splat: x in every lane of width w
(defmacro vsplat (w x)
  (let ((v (gensym "V")) (i (gensym "I")))
    `(let ((,v ,x)) (vlanes ,w (,i) ,v))))
