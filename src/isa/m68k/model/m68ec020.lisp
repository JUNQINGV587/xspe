;;;; m68ec020.lisp - the 680x0 model m68ec020: the MC68EC020: the 68020 with a 24-bit address bus, no coprocessor.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68020UM]: the 68020's instruction set and frames (formats 0, 1, 2,
;;;; 9, A, B); 24 address lines; no FPU or MMU is attached in this model.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68ec020 :family m68k
  :doc "the MC68EC020: the 68020 with a 24-bit address bus, no coprocessor"
  :level 2
  :addr-bits 24
  :frames :m68020
  :sr-mask #xF71F
  :fpu nil
  :mmu nil
  :cacr-mask #xF
  :features (:vbr :msp :t0 :caar :scaled :full-ext :mul64))
(defisa m68ec020 :width 32 :endian :big :state m68k :doc "680x0, the model m68ec020")
