;;;; refuse-width.lisp - a semantics at a width the instruction's encoding does not have is refused, naming both.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

;; mad.f32's leaf fixes FULL: its 16-bit form is another instruction, mad.f16
(format t "mad.f32 at 16 bits:~%")
(defir3sem "mad.f32" (16) :fneg "none" (ir3-s 0))
