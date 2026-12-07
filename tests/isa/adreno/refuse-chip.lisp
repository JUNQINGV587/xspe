;;;; refuse-chip.lisp - a register another chip has is refused, naming the chips it exists on.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "GRAS_SU_STEREO_CNTL on A~DXX:~%" (adreno-chip))
(adreno-reg-spec "GRAS_SU_STEREO_CNTL")
