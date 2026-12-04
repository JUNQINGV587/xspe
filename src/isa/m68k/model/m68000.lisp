;;;; m68000.lisp - the 680x0 model m68000: the MC68000: the family's first member, 16-bit data bus, 24-bit addresses.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] [MC68000UM]. The 68000 programming model: no VBR (the vectors
;;;; at 0), 3-word exception frames and the 7-word frame of a bus or address
;;;; error, address errors on odd word and long accesses.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68000 :family m68k
  :doc "the MC68000: the family's first member, 16-bit data bus, 24-bit addresses"
  :level 0
  :addr-bits 24
  :frames :m68000
  :sr-mask #xA71F
  :fpu nil
  :mmu nil
  :cacr-mask 0
  :features (:odd-fault))
(defisa m68000 :width 32 :endian :big :state m68k :doc "680x0, the model m68000")
