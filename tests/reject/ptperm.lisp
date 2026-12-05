;; SPDX-License-Identifier: GPL-3.0-or-later
;; PT-FIELD of a permission in the sparse form, which keeps only the :sparse-attrs
(in-package :core)
(defptentry prm-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry prm-pte (p 0 0 :present) (ro 1 1 :perm :denies (:write)) (kind 9 2 :attr) (frame 31 12 :target :shift 12))
(defptfmt prm :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12)) :sparse-attrs (kind)
  :levels ((:pd :entry prm-pde :index (31 22)) (:pt :entry prm-pte :index (21 12))))
(defun prm-miss (va access) (declare (type u64 va) (type u8 access)) 0)
(defpt prmt :format prm :storage (:arena) :bounds (:cover #x400000) :form :sparse :miss prm-miss)
(define-entry main "main" () (host-write-udec (pt-field prmt (pt-entry prmt #x1000) 'ro)))
