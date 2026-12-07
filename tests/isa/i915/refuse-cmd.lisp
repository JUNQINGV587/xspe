;;;; refuse-cmd.lisp - a command the generation does not have is refused, naming the generations that have it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i915)

(format t "COMPUTE_WALKER on gen ~D:~%" (i915-gen))
(i915-cmd-spec "COMPUTE_WALKER")
