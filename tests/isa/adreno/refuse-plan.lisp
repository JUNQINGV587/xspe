;;;; refuse-plan.lisp - a state no values of a group's registers give is refused, naming the registers and the state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "the raster group with a front face of code 7 (the abstract state has 0 and 1):~%")
(isel::a6xx-solve-group 'raster (list (cons '(raster front-face) 7)))
