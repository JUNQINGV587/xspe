;;;; pca56.lisp - the Alpha model pca56: the 21164PC (PCA56).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [EV5HRM]: the 21164A with the multimedia extension (MVI).
;;;; IMPLVER 1, AMASK #x101 [AAH] D.? *(unverified)*; a lock range of 16
;;;; bytes *(unverified)*.

(in-package :isa.alpha)

(defmodel pca56 :family alpha
  :doc "the Alpha 21164PC (PCA56)"
  :implver 1
  :amask #x101
  :lock-range 16
  :features (:bwx :mvi))
(defisa pca56 :width 32 :endian :little :state alpha :doc "Alpha AXP, the model pca56")
