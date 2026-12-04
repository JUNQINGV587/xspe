;;;; uvax2.lisp - the VAX model uvax2: the MicroVAX II (the 78032 chip and the 78132 FPU), the MicroVAX subset.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Subsets" *(unverified)*: the MicroVAX chip subset. In
;;;; hardware: the base instructions, F, D and G_floating (the 78132),
;;;; MOVC3 and MOVC5. Emulated through the emulation exception (SCB #xC8):
;;;; the other character string instructions, CRC, the packed decimal
;;;; instructions and EDITPC. H_floating and the octaword instructions are
;;;; reserved instruction faults, which the operating system may emulate.
;;;; 30-bit physical addresses (the memory and the Q22 bus I/O page). SID: CPU type 8
;;;; *(unverified)*. The properties and features are model.lisp's.
;;;;
;;;; Gap (named): these groups are not the exact lists of [VAXARM]'s
;;;; subset chapter, which was not at hand; they are the description's
;;;; choice from memory, kept as the maintainer chose, until checked
;;;; against the manual instruction by instruction.

(in-package :isa.vax)

(defmodel uvax2 :family vax
  :doc "the MicroVAX II: the MicroVAX chip subset"
  :pa-bits 30
  :sid #x08000000
  :iprs (32 33 34 35)
  :cycle-factor 111
  :float-errors :fault
  :emulated (:string :crc :decimal)
  :features (:f-float :d-float :g-float :movc))
(defisa uvax2 :width 16 :endian :little :state vax :doc "VAX, the model uvax2")
