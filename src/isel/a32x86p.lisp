;;;; a32x86p.lisp - AArch32 -> x86-64: every plan proved equal to the AArch32 semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As the PowerPC's (ppcx86p.lisp): for each variant (cost guards writes
;;;; assume) of A32-X86-TILINGS and each write, PROVE-WRITES compares, for
;;;; every value of the fields satisfying the guards, of the registers, the
;;;; state's slots and memory, what the guest instruction writes there
;;;; (A32-EFFECTS with the guest's own memory accesses) with the plan's x86
;;;; forms composed. The register fields stay free where the writes allow it
;;;; (two fields with one value name one register); else the variant's own
;;;; register numbers are assumed too ("pinned"). ITSTATE, a static value
;;;; of the variant, is pinned always: the recompiler gives the plan the
;;;; ITSTATE of its translation. A variant made under a contract
;;;; (search.lisp's *WRITE-CONTRACT*: a flag its block finds dead) is proved
;;;; on the writes it keeps; the one it leaves out is the recompiler's
;;;; liveness to keep right.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(prove-a32-x86 prove-a32-conds print-a32-x86-proofs))

  (defun a32-proof-effects (insn guards writes assume itstate)
    "-> the guest's writes for the proof, those the variant leaves out under
     its contract left out too, and an extra assumption (nil, or the
     variant's field values when the writes need them: pinned)"
    (let ((loose (remove-if-not (lambda (a) (or (guest-flag-field-p insn (car a)) (= (cdr a) 0))) assume))
          (targets (mapcar #'car writes)))
      (flet ((kept (e)
               (if (eq e :fail)
                   e
                   (remove-if (lambda (w) (contract-dropped-p (car w) guards #'a32-write-contract)) e))))
        (multiple-value-bind (e static) (a32-effects insn loose itstate #'identity)
          (let ((e (kept e)))
            (if (and (not (eq e :fail)) (equal (mapcar #'car e) targets)
                     (every (lambda (g) (member g guards :test #'equal)) static))
                (values e nil)
                (values (kept (a32-effects insn assume itstate #'identity))
                        `(and ,@(mapcar (lambda (a) `(= ,(car a) ,(cdr a))) assume)))))))))

  (defun prove-a32-variant (isa name variant)
    "-> the status of VARIANT of instruction NAME of ISA, and whether it was pinned"
    (destructuring-bind (cost guards writes assume) variant
      (declare (ignore cost))
      (let* ((insn (find-insn isa name))
             (itstate (or (cdr (assoc 'itstate assume)) 0))
             (fields (remove 'itstate assume :key #'car))
             (*field-widths* (a32-field-widths insn))
             (*pure-fns* (a32-readers)))
        (multiple-value-bind (effects pin) (a32-proof-effects insn guards writes fields itstate)
          (if (or (eq effects :fail) (not (equal (mapcar #'car effects) (mapcar #'car writes))))
              (list :unsupported "symexec gives other writes")
              (values (prove-writes effects writes :host (isel-host :x86)
                                                   :fields (a32-field-widths insn) :slots *a32-slots*
                                                   :assume `(and (= itstate ,itstate) ,@(strip-contract-guards guards)
                                                                 ,@(and pin (list pin)))
                                                   :isa 'isa.a32::a32)
                      pin))))))

  (defvar *a32-pinned* 0 "variants proved only under their own register numbers")

  (defun prove-a32-x86 ()
    "((name status microseconds) ...) for every variant of every AArch32
     instruction: NAME, or NAME/k for its k-th variant (k > 1)"
    (setq *a32-pinned* 0)
    (x86-tiles)                         ; built once, outside the times
    (loop for (name isa . variants) in (a32-x86-tilings)
          append (loop for v in variants
                       for k from 1
                       collect (multiple-value-bind (r us)
                                   (timed (multiple-value-bind (r pin) (prove-a32-variant isa name v)
                                            (when (and pin (eq (car r) :proved)) (incf *a32-pinned*))
                                            r))
                                 (list (if (= k 1) name (format nil "~(~A~)/~D" name k)) r us)))))

  (defun prove-a32-conds ()
    "((cond status microseconds) ...): each condition's plan (A32-COND-PLANS)
     proved equal to (b2i (condition-holds c)) for every CPSR"
    (loop for (c cost plan expr) in (a32-cond-plans)
          when plan
            collect (multiple-value-bind (r us)
                        (timed (with-a32-x86
                                 (prove-write '(:field cpsr 0 1) expr plan :host (isel-host :x86)
                                                                           :fields '((pc . 32)) :slots *a32-slots*
                                                                           :assume t :isa 'isa.a32::a32)))
                      (list (format nil "cond ~D" c) r us))))

  (defun print-a32-x86-proofs ()
    (prove-report "a32 conditions -> x86-64" (prove-a32-conds))
    (prove-report "a32 -> x86-64" (prove-a32-x86))
    (format t "a32 -> x86-64: ~D proved only under the variant's register numbers~%" *a32-pinned*)))
