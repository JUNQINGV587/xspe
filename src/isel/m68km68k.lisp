;;;; m68km68k.lisp - 680x0 guests on a 680x0 host (the 68000's code on the 68020, the 68040's on itself ...), covered and verified.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pairs of src/isa/m68k with itself, the host side m68k.lisp's tiles
;;;; of the host model: one description in both roles (docs/isa.md). For
;;;; each guest instruction with one data register result (or a store and
;;;; nothing else) besides the CCR, the guest side gives the register's
;;;; value; the generic matcher covers it with the host model's tiles; a
;;;; covering is checked against the guest instruction (its interpreter
;;;; function) on random registers and fields (VERIFY-M68K).
;;;;
;;;; The guest's CCR: a plan covers the register result only. The CCR the
;;;; guest instruction writes is not covered: each plan says so ("ccr not
;;;; covered"), and a translator must leave such an instruction to the
;;;; interpreter where its CCR is live. Gap: covering the CCR (as the
;;;; flags of the host's own instruction, or as an expression of its own).
;;;;
;;;; Both models have 32-bit data registers, so a guest register is the
;;;; host's (no image).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(m68k-m68k-tilings verify-m68k print-m68k-m68k))

  (defun m68k-guest-result (insn)
    "-> the data register field INSN writes (nil for a store), its value and
     trap conditions in the host's terms, whether it writes the CCR; nil
     when it has no such result"
    (multiple-value-bind (key e traps ccr) (m68k-insn-result insn)
      (when key
        (values (if (eq (car key) :reg) (second key) nil)
                (width-normal e insn)
                (mapcar (lambda (tr) (width-normal `(b2i ,tr) insn)) traps)
                ccr))))

  (defun m68k-m68k-tilings (guest host)
    "for each instruction of model GUEST with one data register result or a
     store: (name cost plan dest guards traps), cost and plan nil when the
     tiles of model HOST cover none"
    (insn-pair-tilings guest (m68k-host host) :result #'m68k-guest-result :uwidth t))

  (defun verify-m68k (guest host name plan dest traps samples)
    "VERIFY-INSN-PAIR of GUEST instruction NAME's PLAN on HOST"
    (verify-insn-pair guest (m68k-host host) name plan dest traps samples))

  (defun print-m68k-m68k (guest host &optional (samples 0))
    "every plan of GUEST on HOST (model ISAs), verified on SAMPLES random inputs"
    (let ((ts (m68k-m68k-tilings guest host)) (*print-pretty* nil))
      (format t "~(~A -> ~A~): ~D ~(~A~) tiles (prices: core's generic CPU model)~%"
              guest host (length (m68k-tiles host)) host)
      (dolist (x ts)
        (when (second x)
          (let ((i (find-insn guest (first x))))
            (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ when~{ ~(~A~)~}~]~@[ unless~{ ~(~A~)~}~]~:[~; ccr not covered~]~@[ verified ~A~]~%"
                    (first x) (second x) (plan-ssa (third x)) (fifth x)
                    (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (sixth x))
                    (nth-value 3 (m68k-insn-result i))
                    (and (> samples 0)
                         (format nil "~D/~D" (verify-m68k guest host (first x) (third x) (fourth x) (sixth x) samples)
                                 samples))))))
      (format t "~(~A~): ~D instructions with one data register result or a store, ~D covered~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (format t "~D others: no result to cover (an effective address, control flow, other state)~%"
              (count-if-not (lambda (i) (find (insn-name i) ts :key #'first)) (isa-insn-list guest))))))
