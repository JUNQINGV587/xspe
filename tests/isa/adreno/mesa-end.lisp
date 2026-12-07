;;;; mesa-end.lisp - the counts of tests/isa/adreno/mesa.lisp, after the logs' forms.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(format t "model ~(~A~): ~D shader words, ~D disagree, ~D match two leaves; ~D register names, ~D disagree; ~
           ~D opcodes, ~D disagree; ~D packet headers, ~D not read back; ~D register values, ~D read otherwise~%"
        (adreno-model) (getf *mesa* :ir3) (getf *mesa* :ir3-bad) (getf *mesa* :ir3-two) (getf *mesa* :write)
        (getf *mesa* :write-bad) (getf *mesa* :op) (getf *mesa* :op-bad) (getf *mesa* :pkt) (getf *mesa* :pkt-bad)
        (getf *mesa* :val) (getf *mesa* :val-bad))
