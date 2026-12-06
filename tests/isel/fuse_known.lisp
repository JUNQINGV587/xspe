;;;; fuse_known.lisp - tests for forward known-bits & block-level contracts
;;;; (tools/ctil/src/fuse.c + src/isel/fuse.lisp), checking C vs CL parity
;;;; and SAT equivalence (PROVE-SAME) of FUSE-SIMPLIFY-KNOWN-BITS.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isel)
(setq *print-pretty* nil)

;; 1. C vs Common Lisp parity on known-bits & block-level contracts
(let* ((nodes (vector
               (list :var   -1 -1 -1 0 0.0 -1 0 0)
               (list :var   -1 -1 -1 0 0.0 -1 0 0)
               (list :const -1 -1 -1 2 0.0 -1 0 0)
               (list :shl    0  2 -1 0 0.0 -1 0 0)
               (list :const -1 -1 -1 4 0.0 -1 0 0)
               (list :add    3  4 -1 0 0.0 -1 0 0)
               (list :and    0  4 -1 0 0.0 -1 0 0)
               (list :and    1  4 -1 0 0.0 -1 0 0)
               (list :and    6  7 -1 0 0.0 -1 1 0)
               (list :xor    0  1 -1 0 0.0 -1 0 0)
               (list :or     9  4 -1 0 0.0 -1 1 0)))
       (widths (vector 16 16 16 16 16 16 16 16 16 16 16))
       (tlo    (vector 0 0 0 0 0 0 0 0 0 0 0))
       (thi    (vector 15 255 65535 65535 65535 65535 65535 65535 65535 65535 65535))
       (ik0    (vector 0 #xFFF8 0 0 0 0 0 0 0 0 0))
       (ik1    (vector 0 1 0 0 0 0 0 0 0 0 0))
       (rdem   (vector 0 0 0 0 0 0 0 0 #xFF 0 0))
       (kc (fuse-known-bits nodes widths ik0 ik1))
       (kl (fuse-lisp-known-bits nodes widths ik0 ik1))
       (bc (fuse-block-contracts nodes widths tlo thi ik0 ik1 rdem))
       (bl (fuse-lisp-block-contracts nodes widths tlo thi ik0 ik1 rdem)))
  (flet ((vl-eq (a b)
           (equal (mapcar (lambda (v) (coerce v 'list)) a)
                  (mapcar (lambda (v) (coerce v 'list)) b))))
    (format t "parity known-bits: ~A~%" (vl-eq kc kl))
    (format t "parity block-contracts: ~A~%" (vl-eq bc bl)))
  (format t "range->k0 n0=#x~X kbits->range n1=[~D,~D] dead-flag n9=~D~%"
          (svref (fourth bc) 0)
          (svref (second bc) 1) (svref (third bc) 1)
          (svref (sixth bc) 9)))

;; 2. Simplification cases proved equivalent by SAT (PROVE-SAME)
(let ((cases
       (list
        (list "const-fold-even-sum"
              '(wrap 32 (logand (+ (ash (:reg isa.ppc::ra) 2)
                                   (ash (:reg isa.ppc::rb) 2))
                                3))
              '(wrap 32 0))
        (list "redundant-outer-and"
              '(wrap 32 (logand (logand (:reg isa.ppc::ra) 15) 255))
              '(wrap 32 (logand (:reg isa.ppc::ra) 15)))
        (list "redundant-outer-or"
              '(wrap 32 (logior (logior (:reg isa.ppc::ra) 7) 3))
              '(wrap 32 (logior (:reg isa.ppc::ra) 7)))
        (list "redundant-inner-wrap-add"
              '(wrap 32 (wrap 8 (+ (logand (:reg isa.ppc::ra) 15)
                                   (logand (:reg isa.ppc::rb) 15))))
              '(wrap 32 (+ (logand (:reg isa.ppc::ra) 15)
                           (logand (:reg isa.ppc::rb) 15))))
        (list "asym-and-sound"
              '(wrap 32 (logand (logand (:reg isa.ppc::ra) 15)
                                (logand (:reg isa.ppc::rb) 15)))
              '(wrap 32 (logand (:reg isa.ppc::ra)
                                (logand (:reg isa.ppc::rb) 15)))))))
  (dolist (c cases)
    (destructuring-bind (nm expr want) c
      (let* ((got (fuse-simplify-known-bits expr))
             (pr (prove-same expr got :reg-width 64)))
        (format t "case ~A: match=~A proved=~A~%"
                nm (equal got want) (eq (first pr) :proved))))))

;; 3. Custom leaf-known + demanded-bit contract
(let* ((expr '(wrap 32 (logand (+ (:reg isa.ppc::ra) 4) 3)))
       (got (fuse-simplify-known-bits expr :demanded #xFF
                                      :leaf-known (list (cons '(:reg isa.ppc::ra) (cons 3 0))))))
  (format t "leaf-contract: got=~S~%" got))
