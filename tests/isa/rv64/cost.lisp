;;;; cost.lisp - RV64's prices: core's generic CPU model, by what each instruction's semantics do.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.rv64)

(dolist (insn (isa-insn-list 'rv64))
  (multiple-value-bind (e kind) (rv64-insn-cost insn)
    (format t "~(~a~): ~:[no semantics~;~:*~(~a~) lat ~a rtp ~a units ~d~]~%" (insn-name insn)
            kind (and e (cost-lat e)) (and e (cost-rtp e)) (cost-units e))))
