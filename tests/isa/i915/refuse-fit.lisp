;;;; refuse-fit.lisp - a constant wider than its field is refused, naming the field's width.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i915)

(format t "3DSTATE_VF's 1-bit Indexed Draw Cut Index Enable given 2:~%")
(i915-dword :cmd "3DSTATE_VF" 0 ("Indexed Draw Cut Index Enable" 2))
