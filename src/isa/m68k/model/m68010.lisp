;;;; m68010.lisp - the 680x0 model m68010: the MC68010: the 68000 with a vector base, restartable bus errors, MOVEC, MOVES, RTD.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [M68000PM] [MC68000UM]: format 0 frames with a format/vector word, the
;;;; 29-word format 8 frame of a bus or address error, VBR, SFC and DFC,
;;;; MOVE from SR privileged, MOVE from CCR. Its loop mode is a timing
;;;; matter and not described.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel m68010 :family m68k
  :doc "the MC68010: the 68000 with a vector base, restartable bus errors, MOVEC, MOVES, RTD"
  :level 1
  :addr-bits 24
  :frames :m68010
  :sr-mask #xA71F
  :fpu nil
  :mmu nil
  :cacr-mask 0
  :features (:odd-fault :vbr))
(defisa m68010 :width 32 :endian :big :state m68k :doc "680x0, the model m68010")
