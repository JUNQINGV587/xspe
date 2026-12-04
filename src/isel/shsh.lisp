;;;; shsh.lisp - SuperH guests on a SuperH host (the SH-2's code on the SH-4, each model on itself), covered and verified.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pairs of src/isa/sh with itself, the host side sh.lisp's tiles of
;;;; the host model: one description in both roles (docs/isa.md). For each
;;;; guest instruction with one register result (or a store and nothing
;;;; else) besides SR's bits, the guest side gives the register's value;
;;;; the generic matcher covers it with the host model's tiles; a covering
;;;; is checked against the guest instruction (its interpreter function)
;;;; on random registers and fields (VERIFY-SH).
;;;;
;;;; The guest's T bit: a plan covers the register result only. The SR
;;;; bits the guest instruction writes are not covered: each plan says so
;;;; ("sr not covered"), and a translator must leave such an instruction
;;;; to the interpreter where T is live. Gap: covering T (as the host's own
;;;; T, or as an expression of its own).
;;;;
;;;; Both sides have 32-bit registers, so a guest register is the host's
;;;; (no image). The byte order of guest and host may differ (SH-2 big,
;;;; SH-4 little): a covered store writes the guest's value through the
;;;; guest's memory view, so a pair of different byte orders covers no
;;;; store until the image of memory is described (gap).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(sh-sh-tilings verify-sh print-sh-sh))

  (defun sh-guest-result (insn)
    "-> the register field INSN writes (nil for a store), its value and trap
     conditions in the host's terms, whether it writes an SR bit; nil when it
     has no such result"
    (multiple-value-bind (key e traps sr) (sh-insn-result insn)
      (when key
        (values (if (eq (car key) :reg) (second key) nil)
                (width-normal e insn)
                (mapcar (lambda (tr) (width-normal `(b2i ,tr) insn)) traps)
                sr))))

  (defun sh-sh-tilings (guest host)
    "for each instruction of model GUEST with one register result or a
     store: (name cost plan dest guards traps), cost and plan nil when the
     tiles of model HOST cover none"
    (insn-pair-tilings guest (sh-host host) :result #'sh-guest-result :uwidth t))

  (defun verify-sh (guest host name plan dest traps samples)
    "VERIFY-INSN-PAIR of GUEST instruction NAME's PLAN on HOST"
    (verify-insn-pair guest (sh-host host) name plan dest traps samples))

  (defun print-sh-sh (guest host &optional (samples 0))
    "every plan of GUEST on HOST (model ISAs), verified on SAMPLES random inputs"
    (let ((ts (sh-sh-tilings guest host)) (*print-pretty* nil))
      (format t "~(~A -> ~A~): ~D ~(~A~) tiles (prices: the model's cycles)~%"
              guest host (length (sh-tiles host)) host)
      (dolist (x ts)
        (when (second x)
          (let ((i (find-insn guest (first x))))
            (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ when~{ ~(~A~)~}~]~@[ unless~{ ~(~A~)~}~]~:[~; sr not covered~]~@[ verified ~A~]~%"
                    (first x) (second x) (plan-ssa (third x)) (fifth x)
                    (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (sixth x))
                    (nth-value 3 (sh-insn-result i))
                    (and (> samples 0)
                         (format nil "~D/~D" (verify-sh guest host (first x) (third x) (fourth x) (sixth x) samples)
                                 samples))))))
      (format t "~(~A~): ~D instructions with one register result or a store, ~D covered~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (format t "~D others: no result to cover (T only, control flow, other state)~%"
              (count-if-not (lambda (i) (find (insn-name i) ts :key #'first)) (isa-insn-list guest))))))
