;;;; sem.lisp - GCN's generated multiply-highs against exact arithmetic (gcn_sem).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; gen/sem.lisp's v_mul_hi_* bodies (tools/gcngen/sem.c's reading of
;;;; '(S0 * S1) >> 32') evaluated on edge values next to the high word of the
;;;; exact 64-bit product: the reading once wrapped the product to 32 bits
;;;; first, and every one of them gave 0.

(in-package :isa.gcn)

(defun gs-eval (name &rest srcs)
  (eval (sublis (loop for s in srcs for i from 0 collect (cons (list 'gcn-s i) s))
                (second (first (gcns-body (find-gcn-sem name)))) :test #'equal)))

(defun gs-signed (bits x) (if (logbitp (1- bits) x) (- x (ash 1 bits)) x))

(dolist (c '((#xFFFFFFFF #xFFFFFFFF) (#x80000000 #x80000000) (#x7FFFFFFF #x00000002) (#x12345678 #x9ABCDEF0)
             (#x00FFFFFF #x00FFFFFF) (#x00800000 #x00FFFFFF)))
  (destructuring-bind (a b) c
    (format t "~8,'0X ~8,'0X: v_mul_hi_u32 ~8,'0X (exact ~8,'0X), v_mul_hi_i32 ~8,'0X (exact ~8,'0X), ~
               v_mul_hi_u32_u24 ~8,'0X (exact ~8,'0X), v_mul_hi_i32_i24 ~8,'0X (exact ~8,'0X)~%"
            a b
            (gs-eval "v_mul_hi_u32" a b) (ash (* a b) -32)
            (gs-eval "v_mul_hi_i32" a b) (ldb (byte 32 0) (ash (* (gs-signed 32 a) (gs-signed 32 b)) -32))
            (gs-eval "v_mul_hi_u32_u24" a b) (ash (* (ldb (byte 24 0) a) (ldb (byte 24 0) b)) -32)
            (gs-eval "v_mul_hi_i32_i24" a b)
            (ldb (byte 32 0) (ash (* (gs-signed 24 (ldb (byte 24 0) a)) (gs-signed 24 (ldb (byte 24 0) b))) -32)))))
