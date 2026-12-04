;;;; ev67.lisp - the Alpha model ev67: the 21264A (EV67).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV6HRM]: the 21264 with the count extension (CIX) and prefetch with
;;;; modify intent.
;;;; IMPLVER 2, AMASK #x1307 [AAH] D.? *(unverified)*; a lock range of 64
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev67 :family alpha
  :doc "the Alpha 21264A (EV67)"
  :implver 2
  :amask #x1307
  :lock-range 64
  :features (:bwx :fix :cix :mvi :precise-traps))
(defisa ev67 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev67")
