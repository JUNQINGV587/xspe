;;;; scc68070.lisp - the 680x0 model scc68070: the Philips SCC68070: a 68000-compatible core with on-chip peripherals.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [SCC68070UM] *(unverified)*: the 68000's instruction set; its own long
;;;; bus error frame. Its on-chip segment MMU and peripherals belong to a
;;;; machine and are not described here.
;;;; The properties and features are model.lisp's.

(in-package :isa.m68k)

(defmodel scc68070 :family m68k
  :doc "the Philips SCC68070: a 68000-compatible core with on-chip peripherals"
  :level 0
  :addr-bits 24
  :frames :scc68070
  :sr-mask #xA71F
  :fpu nil
  :mmu nil
  :cacr-mask 0
  :features (:odd-fault))
(defisa scc68070 :width 32 :endian :big :state m68k :doc "680x0, the model scc68070")
