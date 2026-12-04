;;;; jvmjvm.lisp - JVM guests on a JVM host (each edition on itself, JDK 1.0.2's code on SE 21), covered, not verified.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pairs of src/isa/jvm with itself, the host side jvm.lisp's stack
;;;; tiles of the host model: one description in both roles (docs/isa.md).
;;;; For each guest instruction with one result besides sp (a slot, a
;;;; local, or a store), the guest side gives its value with the slots
;;;; named as jvm.lisp names them (Sk, Pk, Ln, a field); the generic
;;;; matcher covers it with the host's tiles. A stack slot of the guest is
;;;; a register of the host: a pair maps both onto the host's locals.
;;;;
;;;; Not verified: VERIFY-PLANS runs a plan on a host whose operands are
;;;; registers; a stack host's plan is its operands pushed in order, and
;;;; neither that emission nor its check is written (jvm.lisp).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(jvm-jvm-tilings print-jvm-jvm))

  (defun jvm-guest-result (insn)
    "-> the register INSN writes (nil for a store), its value and trap
     conditions with the slots named, in the host's terms; nil when it has
     no such result"
    (multiple-value-bind (key e traps) (jvm-insn-result insn)
      (when key
        (let ((*uwidth-leaf* (lambda (x) (cond ((and (consp x) (eq (car x) :reg)) 32)
                                               ((symbolp x) (third (find x (insn-fields insn) :key #'first)))
                                               (t nil)))))
          (values (if (eq (car key) :reg) (second key) nil)
                  (if (eq (car key) :reg)
                      (simp `(wrap 32 ,e))
                      (list (first e) (second e) (simp (third e)) (simp `(wrap ,(second e) ,(fourth e)))))
                  (mapcar (lambda (tr) (simp `(b2i ,tr))) traps))))))

  (defun jvm-jvm-tilings (guest host)
    "for each instruction of model GUEST with one result: (name cost plan dest
     guards traps), cost and plan nil when the tiles of model HOST cover none"
    (insn-pair-tilings guest (jvm-host host) :result #'jvm-guest-result
                       :uwidth (lambda (insn)
                                 (lambda (x) (cond ((and (consp x) (eq (car x) :reg)) 32)
                                                   ((symbolp x) (third (find x (insn-fields insn) :key #'first)))
                                                   (t nil))))))

  (defun print-jvm-jvm (guest host)
    "every plan of GUEST on HOST (model ISAs), and why the others have none"
    (let ((ts (jvm-jvm-tilings guest host)) (*print-pretty* nil))
      (format t "~(~A -> ~A~): ~D ~(~A~) stack tiles, ~D moves to a local (prices: 1, 2 for a trap)~%"
              guest host (length (jvm-tiles host)) host (length (jvm-moves host)))
      (dolist (x ts)
        (when (second x)
          (format t "~(~A~) [~D] -> ~(~A~):~{ ~(~A~)~}~@[ when~{ ~(~A~)~}~]~%"
                  (first x) (second x) (or (fourth x) "memory") (plan-ssa (third x)) (fifth x))))
      (format t "~(~A~): ~D instructions with one result, ~D covered, none verified~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (let ((why (make-hash-table)))
        (dolist (i (isa-insn-list guest))
          (let ((r (jvm-why-not i))) (when r (push (insn-name i) (gethash r why)))))
        (dolist (r '(:writes :control :state :sp :unknown))
          (format t "no result (~(~A~)): ~D~{ ~(~A~)~}~%" r (length (gethash r why)) (reverse (gethash r why))))))))
