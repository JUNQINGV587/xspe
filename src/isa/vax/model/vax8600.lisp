;;;; vax8600.lisp - the VAX model vax8600: the VAX 8600 (Venus), the whole instruction set.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [VAXARM]: the whole instruction set, H_floating included, in hardware
;;;; and microcode *(unverified)*. 30-bit physical addresses. SID: CPU type
;;;; 4 *(unverified)*. The properties and features are model.lisp's.

(in-package :isa.vax)

(defmodel vax8600 :family vax
  :doc "the VAX 8600: the whole instruction set"
  :pa-bits 30
  :sid #x04000000
  :iprs (25 26 32 33 34 35)
  :cycle-factor 60
  :float-errors :fault
  :emulated ()
  :features (:f-float :d-float :g-float :h-float :octaword :movc :string :crc :decimal))
(defisa vax8600 :width 16 :endian :little :state vax :doc "VAX, the model vax8600")
