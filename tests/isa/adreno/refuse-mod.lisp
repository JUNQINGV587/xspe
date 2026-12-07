;;;; refuse-mod.lisp - a modifier on a source that takes none is refused, naming it and what the source takes.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

;; add.u's sources take no modifier (ir3_cat2_absneg gives the integer adds 0)
(format t "add.u r0.x, (neg)r0.y:~%")
(ir3-sem-form (find-ir3-sem "add.u" 32) :mods '(nil (:fneg)))
