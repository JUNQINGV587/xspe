;;;; m68020.lisp - the 680x0 model m68020: the MC68020 with a 68881/68882 FPU and a 68851 PMMU as coprocessors.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68020UM] [MC68881UM] [MC68851UM]: the full 68020 system of a Macintosh II
;;;; class machine, the FPU at coprocessor ID 1 and the PMMU at ID 0.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68020 :family m68k
  :doc "the MC68020 with a 68881/68882 FPU and a 68851 PMMU as coprocessors"
  :level 2
  :addr-bits 32
  :frames :m68020
  :sr-mask #xF71F
  :fpu :6888x
  :mmu :68851
  :cacr-mask #xF
  :features (:vbr :msp :t0 :caar :scaled :full-ext :mul64))
(defisa m68020 :width 32 :endian :big :state m68k :doc "680x0, the model m68020")
