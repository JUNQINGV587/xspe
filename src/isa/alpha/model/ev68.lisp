;;;; ev68.lisp - the Alpha model ev68: the 21264B/C (EV68).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV6HRM]: the EV67's instruction set in a smaller process.
;;;; IMPLVER 2, AMASK #x1307 [AAH] D.? *(unverified)*; a lock range of 64
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev68 :family alpha
  :doc "the Alpha 21264B/C (EV68)"
  :implver 2
  :amask #x1307
  :lock-range 64
  :features (:bwx :fix :cix :mvi :precise-traps))
(defisa ev68 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev68")
