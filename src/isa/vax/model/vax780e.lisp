;;;; vax780e.lisp - the VAX model vax780e: the VAX-11/780 with its first microcode, whose floating errors are traps.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A variant of vax780 (model/vax780.lisp), as the 680x0's variants are
;;;; models of their own. The first VAX-11/780 microcode took a floating
;;;; overflow, underflow or divide by zero as an arithmetic trap (types 3,
;;;; 5, 4) after writing the destination; later microcode revisions, and
;;;; every later VAX, take them as faults (types 8, 10, 9) [VAXARM],
;;;; "Arithmetic Exceptions" *(unverified: from memory; the microcode
;;;; revision that changed it is not known here)*. What the trap writes
;;;; (fpu.lisp) is also unverified. Everything else is vax780's.

(in-package :isa.vax)

(defmodel vax780e :family vax
  :doc "the VAX-11/780 with its first microcode: floating errors are traps"
  :pa-bits 30
  :sid #x01000000
  :iprs (25 26 32 33 34 35)
  :cycle-factor 100
  :float-errors :trap
  :emulated ()
  :features (:f-float :d-float :g-float :h-float :octaword :movc :string :crc :decimal))
(defisa vax780e :width 16 :endian :little :state vax :doc "VAX, the model vax780e")
