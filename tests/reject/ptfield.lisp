;; SPDX-License-Identifier: GPL-3.0-or-later
;; two fields of a page table entry over the same bits
(in-package :core)
(defptentry fld-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry fld-pte (p 0 0 :present) (ro 1 1 :perm :denies (:write)) (kind 7 1 :attr) (frame 31 12 :target :shift 12))
(defptfmt fld :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12))
  :levels ((:pd :entry fld-pde :index (31 22)) (:pt :entry fld-pte :index (21 12))))
(define-entry main "main" () nil)
