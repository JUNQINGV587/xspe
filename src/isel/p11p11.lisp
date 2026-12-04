;;;; p11p11.lisp - PDP-11 guests on a PDP-11 host (each model on itself, the LSI-11's code on the J-11), covered and verified.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pairs of src/isa/pdp11 with itself, the host side p11.lisp's tiles
;;;; of the host model: one description in both roles (docs/isa.md). For
;;;; each guest instruction with one register result (or a store and
;;;; nothing else) besides the PSW's condition codes, the guest side gives
;;;; the register's value; the generic matcher covers it with the host
;;;; model's tiles; a covering is checked against the guest instruction
;;;; (its interpreter function) on random registers and fields
;;;; (VERIFY-P11). The condition codes are not covered ("psw not
;;;; covered"), as the 680x0's CCR. Both sides have 16-bit registers: a
;;;; guest register is the host's. Gap: p11.lisp's (an operand in memory,
;;;; through M-OPERAND, is no tile and no result: the register forms only).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(p11-p11-tilings verify-p11 print-p11-p11))

  (defun p11-guest-result (insn)
    "-> the register field INSN writes (nil for a store), its value and
     trap conditions in the host's terms, whether it writes a condition
     code; nil when it has no such result"
    (multiple-value-bind (key e traps psw) (p11-insn-result insn)
      (when key
        (values (if (eq (car key) :reg) (second key) nil)
                (width-normal e insn)
                (mapcar (lambda (tr) (width-normal `(b2i ,tr) insn)) traps)
                psw))))

  (defun p11-p11-tilings (guest host)
    "for each instruction of model GUEST with one register result or a
     store: (name cost plan dest guards traps), cost and plan nil when the
     tiles of model HOST cover none"
    (insn-pair-tilings guest (p11-host host) :result #'p11-guest-result :uwidth t))

  (defun verify-p11 (guest host name plan dest traps samples)
    "VERIFY-INSN-PAIR of GUEST instruction NAME's PLAN on HOST"
    (verify-insn-pair guest (p11-host host) name plan dest traps samples))

  (defun print-p11-p11 (guest host &optional (samples 0))
    "every plan of GUEST on HOST (model ISAs), verified on SAMPLES random inputs"
    (let ((ts (p11-p11-tilings guest host)) (*print-pretty* nil))
      (format t "~(~A -> ~A~): ~D ~(~A~) tiles (prices: the model's times, ns)~%"
              guest host (length (p11-tiles host)) host)
      (dolist (x ts)
        (when (second x)
          (let ((i (find-insn guest (first x))))
            (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ when~{ ~(~A~)~}~]~@[ unless~{ ~(~A~)~}~]~:[~; psw not covered~]~@[ verified ~A~]~%"
                    (first x) (second x) (plan-ssa (third x)) (fifth x)
                    (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (sixth x))
                    (nth-value 3 (p11-insn-result i))
                    (and (> samples 0)
                         (format nil "~D/~D" (verify-p11 guest host (first x) (third x) (fourth x) (sixth x) samples)
                                 samples))))))
      (format t "~(~A~): ~D instructions with one register result or a store, ~D covered~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (format t "~D others: no result to cover (an effective address, control flow, other state)~%"
              (count-if-not (lambda (i) (find (insn-name i) ts :key #'first)) (isa-insn-list guest))))))
