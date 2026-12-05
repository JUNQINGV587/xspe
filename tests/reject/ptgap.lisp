;; SPDX-License-Identifier: GPL-3.0-or-later
;; a page table format whose index bits leave a gap: 31-22 and 20-12 (bit 21 is in no level)
(in-package :core)
(defptentry gap-pde (p 0 0 :present) (next 31 12 :next :shift 12))
(defptentry gap-pte (p 0 0 :present) (frame 31 12 :target :shift 12))
(defptfmt gap :va-bits 32 :entry-bytes 4 :page-sizes ((:small 12))
  :levels ((:pd :entry gap-pde :index (31 22)) (:pt :entry gap-pte :index (20 12))))
(define-entry main "main" () nil)
