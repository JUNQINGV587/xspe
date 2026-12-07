;;;; refuse-rate.lisp - a binding's rate no attribute can write is refused, naming every register that could write it.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

;; INSTANCED is one bit: an attribute writes its binding's rate as per vertex (0) or per instance (1), never 5
(format t "binding 2's rate as 5 (the input-rate codes are 0 and 1):~%")
(isel::a6xx-solve-group 'vertex-binding (list (cons '(vertex-binding 2 input-rate) 5)))
