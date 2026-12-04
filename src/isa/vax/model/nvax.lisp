;;;; nvax.lisp - the VAX model nvax: the NVAX chip (the VAX 6000 model 600, VAX 7000 era), a subset VAX.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM], "Subsets" *(unverified)*: in hardware the base
;;;; instructions, F, D and G_floating, and the character string
;;;; instructions; emulated through the emulation exception: CRC, the
;;;; packed decimal instructions and EDITPC; H_floating and the octaword
;;;; instructions are reserved instruction faults *(unverified: which
;;;; groups the NVAX leaves to macrocode is from memory)*. 32-bit physical
;;;; addresses. SID: CPU type 19 *(unverified)*. The properties and
;;;; features are model.lisp's.
;;;;
;;;; Gap (named): these groups are not the exact lists of [VAXARM]'s
;;;; subset chapter, which was not at hand; they are the description's
;;;; choice from memory, kept as the maintainer chose, until checked
;;;; against the manual instruction by instruction.

(in-package :isa.vax)

(defmodel nvax :family vax
  :doc "the NVAX: a subset VAX of the VAX 6000/7000 era"
  :pa-bits 32
  :sid #x13000000
  :iprs ()
  :cycle-factor 55
  :float-errors :fault
  :emulated (:crc :decimal)
  :features (:f-float :d-float :g-float :movc :string))
(defisa nvax :width 16 :endian :little :state vax :doc "VAX, the model nvax")
