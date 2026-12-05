;; SPDX-License-Identifier: GPL-3.0-or-later
;; a page table whose form is a variable, not a build constant
(in-package :core)
(defptentry frm-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry frm-pte (p 0 0 :present) (frame 31 12 :target :shift 12))
(defptfmt frm :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12))
  :levels ((:pd :entry frm-pde :index (31 22)) (:pt :entry frm-pte :index (21 12))))
(defvar *frm-form* :fine)
(defun frm-fault (va access level reason) (declare (type u64 va) (type u8 access level reason)) 0)
(defpt frmt :format frm :storage (:arena) :bounds (:cover #x400000) :form *frm-form* :fault frm-fault)
(define-entry main "main" () nil)
