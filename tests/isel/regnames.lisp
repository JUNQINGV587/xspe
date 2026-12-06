;;;; regnames.lisp - REGISTER-FIELD-NAMES made once per ISA, also for an ISA whose instructions have none.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; GUEST-ASSUMPTIONS asks REGISTER-FIELD-NAMES at each instruction; the answer comes from every
;;;; instruction's register fields (GUEST-REGISTER-FIELDS), once per ISA. No 6502 field names a
;;;; register (A, X and Y are the instructions' own): that empty answer is kept too, and a second
;;;; question reads no instruction again.
(in-package :isel)
(let* ((isa (isa.m6502:m6502-model-isa (first (isa.m6502:m6502-models))))
       (made (symbol-function 'guest-register-fields))
       (calls 0))
  (setf (symbol-function 'guest-register-fields)
        (lambda (&rest args) (incf calls) (apply made args)))
  (let* ((names (register-field-names isa)) (first-calls calls))
    (register-field-names isa)
    (format t "~(~A~): ~D instructions, register field names ~S; asked again, instructions read again: ~D~%"
            isa (length (isa-insn-list isa)) names (- calls first-calls)))
  (setf (symbol-function 'guest-register-fields) made))
