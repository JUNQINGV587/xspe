;; SPDX-License-Identifier: GPL-3.0-or-later
;; a page table in an arena with no bounds: the build cannot size it
(in-package :core)
(defptentry bnd-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry bnd-pte (p 0 0 :present) (frame 31 12 :target :shift 12))
(defptfmt bnd :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12))
  :levels ((:pd :entry bnd-pde :index (31 22)) (:pt :entry bnd-pte :index (21 12))))
(defun bnd-fault (va access level reason) (declare (type u64 va) (type u8 access level reason)) 0)
(defpt bndt :format bnd :storage (:arena) :form :fine :fault bnd-fault)
(define-entry main "main" () nil)
