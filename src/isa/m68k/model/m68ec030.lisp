;;;; m68ec030.lisp - the 680x0 model m68ec030: the MC68EC030: the 68030 without its PMMU (access control registers instead).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [MC68030UM]: the 68030's instruction set; AC0/AC1 in place of TT0/TT1
;;;; (they control caching only); no FPU is attached in this model.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68ec030 :family m68k
  :doc "the MC68EC030: the 68030 without its PMMU (access control registers instead)"
  :level 2
  :addr-bits 32
  :frames :m68020
  :sr-mask #xF71F
  :fpu nil
  :mmu nil
  :cacr-mask #x3F1F
  :features (:vbr :msp :t0 :caar :scaled :full-ext :mul64))
(defisa m68ec030 :width 32 :endian :big :state m68k :doc "680x0, the model m68ec030")
