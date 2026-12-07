;;;; refuse-field.lisp - a field the command does not have is refused, naming the command's fields.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i915)

(format t "3DSTATE_VF's field Geometry Distribution Enable on gen ~D:~%" (i915-gen))
(i915-dword :cmd "3DSTATE_VF" 0 ("Geometry Distribution Enable" 1))
