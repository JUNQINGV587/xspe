;;;; m68ec060.lisp - the 680x0 model m68ec060: the MC68EC060: the 68060 without FPU and MMU.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68060UM]: the 68060's integer unit; no M bit (one supervisor stack),
;;;; no T0; the unimplemented integer instructions trap to vector 61.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68ec060 :family m68k
  :doc "the MC68EC060: the 68060 without FPU and MMU"
  :level 2
  :addr-bits 32
  :frames :m68060
  :sr-mask #xA71F
  :fpu nil
  :mmu nil
  :cacr-mask #xF8E0E000
  :features (:vbr :scaled :full-ext :unimp-int))
(defisa m68ec060 :width 32 :endian :big :state m68k :doc "680x0, the model m68ec060")
