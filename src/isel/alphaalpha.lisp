;;;; alphaalpha.lisp - Alpha guests on an Alpha host (the EV4's code on the EV67, each model on itself), covered and verified.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pairs of src/isa/alpha with itself, the host side alpha.lisp's
;;;; tiles of the host model: one description in both roles (docs/isa.md).
;;;; For each guest instruction with one register result (or a store and
;;;; nothing else) besides the cycle counter's and the lock's writes, the
;;;; guest side gives the register's value; the generic matcher covers it
;;;; with the host model's tiles; a covering is checked against the guest
;;;; instruction (its interpreter function) on random registers and fields
;;;; (VERIFY-ALPHA).
;;;;
;;;; Not covered by a plan: the guest's cycle counter (a translator adds a
;;;; block's guest cycles, src/isa/alpha/lat.lisp), the lock flag a store
;;;; clears (each such plan says "lock not covered": a translator keeps the
;;;; guest's lock where an LDx_L/STx_C sequence is live) and the FPCR
;;;; exception bits an FP operation sets ("fpcr not covered": the host's
;;;; FPCR holds the guest's). The F registers are the guest's second
;;;; register class, covered as the GPRs (host.lisp); a sample sets them,
;;;; and FPCR, when the instruction reads them. Both
;;;; sides have 64-bit registers and are little-endian, so a guest register
;;;; is the host's and a store needs no image.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(alpha-alpha-tilings verify-alpha print-alpha-alpha))

  (defun alpha-guest-result (insn)
    "-> the register field INSN writes (nil for a store), its value and trap
     conditions in the host's terms, its clobbers; nil when it has no such
     result"
    (multiple-value-bind (key e traps clobbers) (alpha-insn-result insn)
      (when key
        (values (case (car key) (:reg (second key)) (:rf key) (t nil))
                (width-normal e insn)
                (mapcar (lambda (tr) (width-normal `(b2i ,tr) insn)) traps)
                clobbers))))

  (defun alpha-alpha-tilings (guest host)
    "for each instruction of model GUEST with one register result or a
     store: (name cost plan dest guards traps), cost and plan nil when the
     tiles of model HOST cover none"
    (with-insn-canon-memo
      (insn-pair-tilings guest (alpha-host host) :result #'alpha-guest-result :uwidth t)))

  (defun verify-alpha (guest host name plan dest traps samples)
    "VERIFY-INSN-PAIR of GUEST instruction NAME's PLAN on HOST"
    (with-insn-canon-memo
      (verify-insn-pair guest (alpha-host host) name plan dest traps samples
                        :files (alpha-sampled-files guest name) :clobbered '(fpcr))))

  (defun alpha-sampled-files (guest name)
    "the files a sample of GUEST instruction NAME sets besides the GPRs: the F
     registers and FPCR when it reads or writes them"
    (let* ((insn (find-insn guest name)) (body (insn-canon insn)) (fname (fpr-file-name guest)))
      (append (and (tree-has-head-p body :rf fname) (list fname))
              (and (or (tree-has-head-p body :rf 'isa.alpha::fpcr) (tree-has-head-p body :flag 'isa.alpha::fpcr))
                   (list 'isa.alpha::fpcr)))))

  (defun tree-has-head-p (x head name)
    "does X hold a form (HEAD NAME ...)?"
    (and (consp x) (not (eq (car x) 'quote))
         (or (and (eq (car x) head) (eq (second x) name))
             (some (lambda (y) (tree-has-head-p y head name)) x))))

  (defun print-alpha-alpha (guest host &optional (samples 0))
    "every plan of GUEST on HOST (model ISAs), verified on SAMPLES random inputs"
    (with-insn-canon-memo (print-alpha-alpha-1 guest host samples)))

  (defun print-alpha-alpha-1 (guest host samples)
    "PRINT-ALPHA-ALPHA, inside its memo"
    (let ((ts (alpha-alpha-tilings guest host)) (*print-pretty* nil))
      (format t "~(~A -> ~A~): ~D ~(~A~) tiles (prices: the model's latency tables)~%"
              guest host (length (alpha-tiles host)) host)
      (dolist (x ts)
        (when (second x)
          (let ((i (find-insn guest (first x))))
            (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ when~{ ~(~A~)~}~]~@[ unless~{ ~(~A~)~}~]~:[~; lock not covered~]~:[~; fpcr not covered~]~@[ verified ~A~]~%"
                    (first x) (second x) (plan-ssa (third x)) (fifth x)
                    (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (sixth x))
                    (member :lock (nth-value 3 (alpha-insn-result i)))
                    (member :fpcr (nth-value 3 (alpha-insn-result i)))
                    (and (> samples 0)
                         (format nil "~D/~D" (verify-alpha guest host (first x) (third x) (fourth x) (sixth x) samples)
                                 samples))))))
      (format t "~(~A~): ~D instructions with one register result or a store, ~D covered~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (format t "~D others: no result to cover (control flow, other state, a trap held in the shadow)~%"
              (count-if-not (lambda (i) (find (insn-name i) ts :key #'first)) (isa-insn-list guest))))))
