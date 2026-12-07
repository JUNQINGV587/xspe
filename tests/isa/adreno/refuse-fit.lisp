;;;; refuse-fit.lisp - a constant that does not fit its field is refused, naming the value and the width.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "GRAS_SU_CNTL.LINE_MODE (one bit) set to 2:~%")
(adreno-reg-value "GRAS_SU_CNTL" :line_mode 2)
