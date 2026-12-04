;;;; cpu32.lisp - the 680x0 model cpu32: the CPU32 (68332 class): the 68010's model with parts of the 68020's, TBL and LPSTOP.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [CPU32RM]: no full extension word (scaled brief index only), no
;;;; bit fields, CAS or coprocessor interface; TBL, LPSTOP and BGND; format 0,
;;;; 2 and C frames; 24 external address lines (the 68332's).
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel cpu32 :family m68k
  :doc "the CPU32 (68332 class): the 68010's model with parts of the 68020's, TBL and LPSTOP"
  :level 1
  :addr-bits 24
  :frames :cpu32
  :sr-mask #xE71F
  :fpu nil
  :mmu nil
  :cacr-mask 0
  :features (:odd-fault :vbr :t0 :scaled :mul64))
(defisa cpu32 :width 32 :endian :big :state m68k :doc "680x0, the model cpu32")
