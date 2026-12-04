;;;; m68ec040.lisp - the 680x0 model m68ec040: the MC68EC040: the 68040 without FPU and MMU.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68040UM]: the 68040's integer unit and caches; ITT/DTT as access
;;;; control registers; F-line FPU instructions trap (format 4).
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68ec040 :family m68k
  :doc "the MC68EC040: the 68040 without FPU and MMU"
  :level 2
  :addr-bits 32
  :frames :m68040
  :sr-mask #xF71F
  :fpu nil
  :mmu nil
  :cacr-mask #x80008000
  :features (:vbr :msp :t0 :scaled :full-ext :mul64))
(defisa m68ec040 :width 32 :endian :big :state m68k :doc "680x0, the model m68ec040")
