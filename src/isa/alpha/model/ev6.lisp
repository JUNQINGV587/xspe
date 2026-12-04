;;;; ev6.lisp - the Alpha model ev6: the 21264 (EV6).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV6HRM]: BWX, FIX (square root, ITOFx, FTOIx), MVI and precise
;;;; arithmetic trap reporting.
;;;; IMPLVER 2, AMASK #x303 [AAH] D.? *(unverified)*; a lock range of 64
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev6 :family alpha
  :doc "the Alpha 21264 (EV6)"
  :implver 2
  :amask #x303
  :lock-range 64
  :features (:bwx :fix :mvi :precise-traps))
(defisa ev6 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev6")
