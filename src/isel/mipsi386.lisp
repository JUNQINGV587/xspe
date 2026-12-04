;;;; mipsi386.lisp - the R3000A (the PS1's CPU) on IA-32: each model's coverings, verified and proved.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair of a 32-bit MIPS guest with the IA-32 host (i386.lisp): for
;;;; each guest instruction with one GPR result, or a store and nothing
;;;; else (guest-mips.lisp), the guest side gives the expression to cover in
;;;; the host's terms, the generic matcher covers it with the tiles of the
;;;; build's i386 model, priced by its cost model, and
;;;;
;;;;  - VERIFY-MIPS-I386 runs the guest instruction (its interpreter
;;;;    function) and the plan (the tiles' bodies) on random registers,
;;;;    fields and memory, and compares, the trap conditions too;
;;;;  - PROVE-MIPS-I386 proves the plan equal to what the instruction writes
;;;;    as symexec finds it (prove.lisp: SAT), for every value of its
;;;;    registers, fields and memory.
;;;;
;;;; The host's terms. A guest register is a host register holding its low
;;;; 32 bits: the R3000A's registers are 32 bits [R3000A] (its state's slot
;;;; is wider, the R5900 sharing the struct). A guest read of register r is
;;;; (wrap 32 (:reg r)), (:reg r) then a 32-bit leaf; a result is written as
;;;; (wrap 32 v). The proof checks this view: it compares the plan, its
;;;; registers read as (wrap 32 x), with the guest's own expression, which
;;;; reads the whole slot. Memory: the guest's accesses as the host's
;;;; (HOST-MEMORY-MODEL), at the offsets of the build's host map, which the
;;;; guest's semantics already hold (i386.lisp's header).
;;;;
;;;; Loads, the load delay and traps are as on the R5900 host
;;;; (mipsmips.lisp's header): the plan is the value the load delivers, a
;;;; translator places it after the next instruction; a trap condition is
;;;; part of the plan, tested before it.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(mips-i386-tilings verify-mips-i386 prove-mips-i386 print-mips-i386))

  (defun mips-i386-uwidth (insn)
    "the leaves' widths in the host's terms: a register 32 bits, a field its own"
    (lambda (x)
      (cond ((and (consp x) (eq (car x) :reg)) 32)
            ((symbolp x) (third (find x (insn-fields insn) :key #'first)))
            (t nil))))

  (defun mips-i386-normal (x insn)
    "X with the wraps and sign extensions that cannot change it dropped
     (WIDTH-NORMAL's normal form, under the host's leaf widths)"
    (let ((*uwidth-leaf* (mips-i386-uwidth insn)))
      (let ((y (simp (width-tidy (simp x)))))
        (loop for z = (simp (width-tidy y)) until (equal z y) do (setq y z))
        y)))

  (defun mips-i386-host (e insn)
    "E, a value or a store of R3000A instruction INSN, in the host's terms
     (header)"
    (let* ((regs (loop for f in (insn-fields insn)
                       collect (cons (list :reg (first f)) `(wrap 32 (:reg ,(first f))))))
           (x (host-memory-model (sublis regs e :test #'equal) (isel-host :i386) (insn-isa insn))))
      (if (and (consp x) (eq (car x) 'x86-store))
          (list (first x) (second x) (mips-i386-normal (third x) insn)
                (mips-i386-normal `(wrap ,(second x) ,(fourth x)) insn))
          (mips-i386-normal `(wrap 32 ,x) insn))))

  (defun mips-i386-result (insn)
    "-> the register field written (nil for a store), the value and the trap
     conditions in the host's terms; nil when INSN has no such result"
    (multiple-value-bind (dest e traps ok) (mips-guest-raw insn)
      (when ok
        (values dest (mips-i386-host e insn)
                (mapcar (lambda (tr) (mips-i386-normal (sublis (loop for f in (insn-fields insn)
                                                                     collect (cons (list :reg (first f))
                                                                                   `(wrap 32 (:reg ,(first f)))))
                                                               `(b2i ,tr) :test #'equal)
                                                       insn))
                        traps)))))

  (defun mips-i386-tilings (guest)
    "for each instruction of the 32-bit MIPS model GUEST with one GPR result,
     or a store and nothing else: (name cost plan dest guards traps), cost
     and plan nil when the build model's tiles cover none"
    (insn-pair-tilings guest (isel-host :i386) :result #'mips-i386-result
                       :uwidth #'mips-i386-uwidth :static-fields t))

  (defun verify-mips-i386 (guest name plan dest traps samples)
    "VERIFY-INSN-PAIR of GUEST instruction NAME's PLAN, a guest register held
     as its low 32 bits"
    (verify-insn-pair guest (isel-host :i386) name plan dest traps samples
                      :image (lambda (v) (ldb (byte 32 0) v))))

  (defun prove-mips-i386 (guest tilings)
    "((name status microseconds) ...): each plan of TILINGS proved equal to
     the value GUEST's instruction writes (its load's value in flight; the
     trap conditions apart) as symexec finds it"
    (loop for (name cost plan dest) in tilings
          when plan
            collect (multiple-value-bind (r us)
                        (timed
                          (let ((insn (find-insn guest name)))
                            (prove-write (if dest (list :gpr dest) '(:store))
                                         (nth-value 1 (mips-guest-raw insn))
                                         plan :host (isel-host :i386)
                                         :fields (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))
                                         :isa guest)))
                      (list name r us))))

  (defun print-mips-i386 (guest &optional (samples 0))
    "every plan of GUEST on the build's i386 model, verified on SAMPLES random
     inputs, then proved; the forms the plans hold, each checked against the
     model"
    (let ((ts (mips-i386-tilings guest)) (*print-pretty* nil) (forms nil))
      (format t "~(~A~) -> i386 (~(~A~), cost model ~(~A~)): ~D tiles~%"
              guest (isa.i386::i386-model) *cost-cpu* (length (i386-tiles)))
      (dolist (x ts)
        (when (second x)
          (dolist (f (i386-plan-forms (third x))) (pushnew f forms))
          (format t "~(~A~) [~D]~{ ~(~A~)~}~@[ unless~{ ~(~A~)~}~]~@[ verified ~A~]~%"
                  (first x) (second x) (plan-ssa (third x))
                  (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (sixth x))
                  (and (> samples 0)
                       (format nil "~D/~D" (verify-mips-i386 guest (first x) (third x) (fourth x) (sixth x) samples)
                               samples)))))
      (format t "~(~A~): ~D instructions with one GPR result or a store, ~D covered~%"
              guest (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts)))
      (prove-report (format nil "~(~A~) -> i386 (~(~A~))" guest (isa.i386::i386-model)) (prove-mips-i386 guest ts))
      (setq forms (sort forms #'string< :key #'symbol-name))
      (format t "forms of the plans:~{ ~(~A~)~}~%" forms)
      (format t "forms the model ~(~A~) has not:~{ ~(~A~)~}~%" (isa.i386::i386-model)
              (remove-if (lambda (f) (isa.i386::i386-form-in-model-p (isa.i386::i386-form f))) forms)))))
