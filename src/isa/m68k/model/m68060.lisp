;;;; m68060.lisp - the 680x0 model m68060: the MC68060: integer unit, MMU and FPU (a subset) on one chip.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68060UM]: the FPU implements less than the 68040's (fpu.lisp); the
;;;; unimplemented integer and FP instructions trap for software.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68060 :family m68k
  :doc "the MC68060: integer unit, MMU and FPU (a subset) on one chip"
  :level 2
  :addr-bits 32
  :frames :m68060
  :sr-mask #xA71F
  :fpu :m68060
  :mmu :68060
  :cacr-mask #xF8E0E000
  :features (:vbr :scaled :full-ext :unimp-int))
(defisa m68060 :width 32 :endian :big :state m68k :doc "680x0, the model m68060")
