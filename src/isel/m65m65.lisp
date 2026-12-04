;;;; m65m65.lisp - 6502 -> 6502: one description in both roles, covered and verified.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The identity pair of the 6502 family, as rv64rv64.lisp is RV64's: the
;;;; guest side reads each instruction's semantics as an expression to
;;;; cover, the host side (m65.lisp) reads the same semantics as tiles, the
;;;; generic matcher covers the one with the other, and VERIFY-M65 runs the
;;;; guest instruction (its interpreter function) and the plan (the tiles'
;;;; bodies) on random state and compares what they write. A plan that
;;;; differs would mean the description reads differently in its two roles.
;;;;
;;;; The guest side is M65-INSN-RESULT's too: an instruction with one
;;;; register or one store as its result (flags are clobbers, the cycles
;;;; bookkeeping). Its target is (:rf gpr n), n the register (A 0, X 1, Y 2:
;;;; the 6502 has no register fields), or (:store).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(m65-m65-tilings verify-m65 print-m65-m65))

  (defun m65-target (key)
    (if (eq (car key) :reg)
        (list :rf 'isa.m6502::gpr (symbol-value (second key)))
        '(:store)))

  (defun m65-m65-tilings ()
    "for each instruction of the host model with one result: (name cost
     plan target), cost and plan nil when no covering exists"
    (let ((host (m65-host)) (out nil))
      (with-isel-host (host)
        (dolist (insn (isa-insn-list (isa.m6502::m6502-model-isa (m65-host-model))) (nreverse out))
          (multiple-value-bind (key e) (m65-insn-result insn)
            (when key
              (let* ((target (m65-target key))
                     (kind (if (eq (car key) :reg) (m65-reg-kind (second key)) :effect))
                     (leaves (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))))
                (multiple-value-bind (cost plan)
                    (one-write-result insn
                                      (lambda (i) (list (list (guest-assumptions i) (list (cons target (simp e))) nil)))
                                      (lambda (tg x assume guards-fn)
                                        (declare (ignore tg assume guards-fn))
                                        (cover x kind leaves (make-hash-table :test 'equal))))
                  (push (list (insn-name insn) cost plan target) out)))))))))

  (defun verify-m65 (name plan target samples)
    "how many of SAMPLES random runs of the host model's instruction NAME
     agree with PLAN (VERIFY-PLANS)"
    (let ((insn (find-insn (isa.m6502::m6502-model-isa (m65-host-model)) name)))
      (values (verify-plans insn (list (cons target plan)) samples :assume (guest-assumptions insn)
                            :host (m65-host)))))

  (defun print-m65-m65 (&optional (samples 0))
    (let ((ts (m65-m65-tilings)) (*print-pretty* nil))
      (format t "~(~A~) tiles: ~D (the cost of a tile: its cycles)~%" (m65-host-model) (length (m65-tiles)))
      (dolist (x ts)
        (when (second x)
          (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ verified ~A~]~%" (first x) (second x) (plan-ssa (third x))
                  (and (> samples 0)
                       (format nil "~D/~D" (verify-m65 (first x) (third x) (fourth x) samples) samples)))))
      (format t "~D instructions with one result, ~D covered~%" (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts))))))
