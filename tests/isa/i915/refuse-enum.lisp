;;;; refuse-enum.lisp - a value an enum does not have is refused, naming its values.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i915)

(format t "3D_Compare_Function's value SOMETIMES:~%")
(i915-enum-value "3D_Compare_Function" "SOMETIMES")
