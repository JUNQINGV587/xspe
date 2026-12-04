;;;; m68040.lisp - the 680x0 model m68040: the MC68040: integer unit, MMU and FPU (a subset of the 68881's) on one chip.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68040UM]: the FPU implements the arithmetic and moves; the
;;;; transcendental functions, FMOVECR, packed decimal and unnormalized
;;;; data trap for software (fpu.lisp).
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68040 :family m68k
  :doc "the MC68040: integer unit, MMU and FPU (a subset of the 68881's) on one chip"
  :level 2
  :addr-bits 32
  :frames :m68040
  :sr-mask #xF71F
  :fpu :m68040
  :mmu :68040
  :cacr-mask #x80008000
  :features (:vbr :msp :t0 :scaled :full-ext :mul64))
(defisa m68040 :width 32 :endian :big :state m68k :doc "680x0, the model m68040")
