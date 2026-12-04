;;;; ev45.lisp - the Alpha model ev45: the 21064A (EV45).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV4HRM]: the 21064 with larger caches and a faster divider; the base
;;;; architecture only.
;;;; IMPLVER 0, AMASK #x0 [AAH] D.? *(unverified)*; a lock range of 16
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev45 :family alpha
  :doc "the Alpha 21064A (EV45)"
  :implver 0
  :amask #x0
  :lock-range 16
  :features ())
(defisa ev45 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev45")
