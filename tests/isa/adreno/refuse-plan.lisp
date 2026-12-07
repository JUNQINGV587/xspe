;;;; refuse-plan.lisp - a state no value of the register's fields gives is refused, naming the fields and the state.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "GRAS_SU_CNTL for a front face of code 7 (the abstract state has 0 and 1):~%")
(a6xx-plan "GRAS_SU_CNTL" (list (cons '(raster front-face) 7)))
