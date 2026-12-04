;;;; ev5.lisp - the Alpha model ev5: the 21164 (EV5).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV5HRM]: the base architecture only.
;;;; IMPLVER 1, AMASK #x0 [AAH] D.? *(unverified)*; a lock range of 16
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev5 :family alpha
  :doc "the Alpha 21164 (EV5)"
  :implver 1
  :amask #x0
  :lock-range 16
  :features ())
(defisa ev5 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev5")
