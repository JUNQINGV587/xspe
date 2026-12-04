;;;; m68030.lisp - the 680x0 model m68030: the MC68030 with its PMMU and a 68881/68882 FPU.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68030UM] [MC68881UM]: on-chip caches and PMMU (TC, CRP, SRP, TT0, TT1,
;;;; MMUSR), the FPU at coprocessor ID 1.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68030 :family m68k
  :doc "the MC68030 with its PMMU and a 68881/68882 FPU"
  :level 2
  :addr-bits 32
  :frames :m68020
  :sr-mask #xF71F
  :fpu :6888x
  :mmu :68030
  :cacr-mask #x3F1F
  :features (:vbr :msp :t0 :caar :scaled :full-ext :mul64))
(defisa m68030 :width 32 :endian :big :state m68k :doc "680x0, the model m68030")
