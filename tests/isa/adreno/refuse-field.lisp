;;;; refuse-field.lisp - a register field the chip lacks is refused, naming the register and its fields.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "GRAS_SU_CNTL's field CULL_SIDEWAYS on A~DXX:~%" (adreno-chip))
(adreno-field-spec (adreno-reg-spec "GRAS_SU_CNTL") "CULL_SIDEWAYS")
