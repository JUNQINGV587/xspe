;;;; refuse-op.lisp - an EU opcode the model's encoding does not have is refused, naming the encodings that have it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i915)

(format t "dp4a in the ~A encoding:~%" (i915-encoding))
(i915-eu-word :lo "dp4a")
