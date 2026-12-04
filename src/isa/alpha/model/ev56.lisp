;;;; ev56.lisp - the Alpha model ev56: the 21164A (EV56).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV5HRM]: the 21164 with the byte/word extension (BWX).
;;;; IMPLVER 1, AMASK #x1 [AAH] D.? *(unverified)*; a lock range of 16
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel ev56 :family alpha
  :doc "the Alpha 21164A (EV56)"
  :implver 1
  :amask #x1
  :lock-range 16
  :features (:bwx))
(defisa ev56 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model ev56")
