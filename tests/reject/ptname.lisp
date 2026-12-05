;; SPDX-License-Identifier: GPL-3.0-or-later
;; the build's XSPE_PT_FORMS names a table that no DEFPT declares
(in-package :core)
(defmodel build :family build :role :build :machine :nx :mode :mle :pt-forms ((gmmu . :fine) (nosuch . :sparse))
  :features ())
(defptentry nam-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry nam-pte (p 0 0 :present) (frame 31 12 :target :shift 12))
(defptfmt nam :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12))
  :levels ((:pd :entry nam-pde :index (31 22)) (:pt :entry nam-pte :index (21 12))))
(defun gmmu-fault (va access level reason) (declare (type u64 va) (type u8 access level reason)) 0)
(defpt gmmu :format nam :storage (:arena) :bounds (:cover #x400000) :fault gmmu-fault)
(define-entry main "main" () nil)
