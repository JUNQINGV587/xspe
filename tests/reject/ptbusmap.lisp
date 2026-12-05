;; SPDX-License-Identifier: GPL-3.0-or-later
;; PT-MAP on a table in the guest's memory: the guest writes its own tables
(in-package :core)
(defptentry bus-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry bus-pte (p 0 0 :present) (frame 31 12 :target :shift 12))
(defptfmt busf :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12))
  :levels ((:pd :entry bus-pde :index (31 22)) (:pt :entry bus-pte :index (21 12))))
(defun busp-read32 (a) (declare (type u32 a)) (mem-read 32 a :le))
(defun bus-fault (va access level reason) (declare (type u64 va) (type u8 access level reason)) 0)
(defpt bust :format busf :storage (:bus busp 32) :root #x10000 :form :fine :fault bus-fault :target (:flat))
(define-entry main "main" () (pt-map bust #x1000 #x2000 #x1000))
