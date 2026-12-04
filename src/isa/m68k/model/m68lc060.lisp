;;;; m68lc060.lisp - the 680x0 model m68lc060: the MC68LC060: the 68060 without FPU.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68060UM]: the 68060 with its MMU, no FPU.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68lc060 :family m68k
  :doc "the MC68LC060: the 68060 without FPU"
  :level 2
  :addr-bits 32
  :frames :m68060
  :sr-mask #xA71F
  :fpu nil
  :mmu :68060
  :cacr-mask #xF8E0E000
  :features (:vbr :scaled :full-ext :unimp-int))
(defisa m68lc060 :width 32 :endian :big :state m68k :doc "680x0, the model m68lc060")
