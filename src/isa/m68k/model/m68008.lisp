;;;; m68008.lisp - the 680x0 model m68008: the MC68008: the 68000 with an 8-bit data bus.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68000UM]: the 68000's programming model and instruction set; its
;;;; 48-pin package has 20 address lines (the 52-pin one 22): this model is
;;;; the 48-pin part's.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68008 :family m68k
  :doc "the MC68008: the 68000 with an 8-bit data bus"
  :level 0
  :addr-bits 20
  :frames :m68000
  :sr-mask #xA71F
  :fpu nil
  :mmu nil
  :cacr-mask 0
  :features (:odd-fault))
(defisa m68008 :width 32 :endian :big :state m68k :doc "680x0, the model m68008")
