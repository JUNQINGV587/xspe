;;;; m68lc040.lisp - the 680x0 model m68lc040: the MC68LC040: the 68040 without FPU.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68040UM]: the 68040's integer unit, caches and MMU; F-line FPU
;;;; instructions trap (format 4).
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68lc040 :family m68k
  :doc "the MC68LC040: the 68040 without FPU"
  :level 2
  :addr-bits 32
  :frames :m68040
  :sr-mask #xF71F
  :fpu nil
  :mmu :68040
  :cacr-mask #x80008000
  :features (:vbr :msp :t0 :scaled :full-ext :mul64))
(defisa m68lc040 :width 32 :endian :big :state m68k :doc "680x0, the model m68lc040")
