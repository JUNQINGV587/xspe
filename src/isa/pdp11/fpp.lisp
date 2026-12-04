;;;; fpp.lisp - the PDP-11's FP11 floating point processor (not described yet: refused).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.pdp11)

;; a word 170000-177777 outside the FP11's table (exec.lisp)
(defmacro fp-illegal () `(refuse +refused-undescribed+))
