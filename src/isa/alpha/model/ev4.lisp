;;;; ev4.lisp - the Alpha model ev4: the 21064 (EV4).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV4HRM]: the first Alpha chip; the base architecture only.
;;;; IMPLVER 0, AMASK #x0 [AAH] D.? *(unverified)*; a lock range of 16
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev4 :family alpha
  :doc "the Alpha 21064 (EV4)"
  :implver 0
  :amask #x0
  :lock-range 16
  :features ())
(defisa ev4 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev4")
