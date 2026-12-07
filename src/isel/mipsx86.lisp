;;;; mipsx86.lisp - the VR4300 on x86-64: its coverings, proved.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair of the VR4300 (an N64 build's model of src/isa/mips) with the
;;;; x86-64 host (x86.lisp): for each instruction with one GPR result
;;;; (guest-mips.lisp), the guest side gives the value it writes, the generic
;;;; matcher covers it with the build's x86-64 tiles, priced by its cost
;;;; model, and
;;;;
;;;;  - PRINT-VR4300-X86 proves each plan equal to what the instruction
;;;;    writes as symexec finds it (prove.lisp: SAT), for every value of its
;;;;    registers and fields.
;;;;
;;;; The host's terms. A guest GPR is 64 bits, as a host register is: (:reg
;;;; f) is a 64-bit leaf and a result is written whole, (wrap 64 v). A 32-bit
;;;; operation's (wrap 64 (sext 32 x)) is the cover's to find (a 32-bit form
;;;; and a sign extension), as every other form: this file states only the
;;;; guest's value. On IA-32 the same guest is two halves of 32 bits
;;;; (mipsi386.lisp); the branches and loads a block holds are each pair's
;;;; cover of what guest-mips.lisp says of them (VR4300-BRANCH-INFO,
;;;; VR4300-LOAD-INFO):
;;;;
;;;;  - a conditional branch: its condition (b2i C) into nnpc, the 32-bit slot
;;;;    where a block keeps it (src/rec/mipsx86.lisp);
;;;;  - a load from RDRAM: the address VA, 64 bits, which the block tests
;;;;    itself (a sign-extended 32-bit KSEG0 or KSEG1 address, aligned, in
;;;;    RDRAM), and the value V, the loaded bits as the register (:reg 64).
;;;;
;;;; A trap condition (ADD's overflow) is part of a plan, tested before it;
;;;; the recompiler leaves such an instruction to the interpreter (no plan
;;;; tests one yet), as on IA-32.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(vr4300-x86-variants vr4300-x86-branch-variants vr4300-x86-load-variants
            prove-vr4300-x86 print-vr4300-x86 print-vr4300-x86-branches print-vr4300-x86-loads))

  (defun mips-x86-uwidth (insn)
    "the leaves' widths in the host's terms: a register 64 bits, a field its own"
    (lambda (x)
      (cond ((and (consp x) (eq (car x) :reg)) 64)
            ((symbolp x) (third (find x (insn-fields insn) :key #'first)))
            (t nil))))

  (defun mips-x86-normal (x insn)
    "X with the wraps and sign extensions that cannot change it dropped
     (WIDTH-NORMAL's normal form, under the host's leaf widths)"
    (let ((*uwidth-leaf* (mips-x86-uwidth insn)))
      (let ((y (simp (width-tidy (simp x)))))
        (loop for z = (simp (width-tidy y)) until (equal z y) do (setq y z))
        y)))

  (defun mips-x86-fields (insn)
    (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn)))

  (defun vr4300-x86-writes (insn)
    "-> the writes ((target . host expression)) of VR4300 instruction INSN
     with one GPR result, the guest's value, and its trap conditions in the
     host's terms; nil for another instruction"
    (multiple-value-bind (dest e traps ok) (mips-guest-raw insn)
      (when (and ok dest)
        (values (list (cons (list :gpr dest) (mips-x86-normal `(wrap 64 ,e) insn)))
                e
                (mapcar (lambda (tr) (mips-x86-normal `(b2i ,tr) insn)) traps)))))

  (defun vr4300-x86-search (insn writes)
    "the variants of the build model's x86-64 tiles that cover WRITES of INSN"
    (search-variants insn
                     (lambda (i) (list (list (guest-assumptions i) writes (lambda () (insn-pair-guards i)))))
                     (normal-cover-strategy (mips-x86-fields insn))))

  (defmacro with-vr4300-x86 ((insn &optional (tiles :safe)) &body body)
    "BODY with the cover bound to the x86-64 host, INSN's leaf widths and
     fields, and the tiles: :safe those that cannot trap, :all every one"
    (let ((host (gensym)) (all (gensym)))
      `(let* ((,host (isel-host :x86))
              (,all (funcall (host-entry ,host :tiles))))
         (with-isel-host (,host)
           (let ((*uwidth-leaf* (mips-x86-uwidth ,insn))
                 (*field-widths* (mips-x86-fields ,insn))
                 (*tile-source* (if (eq ,tiles :all)
                                    (lambda () ,all)
                                    (lambda () (remove-if (lambda (tl) (getf tl :traps)) ,all)))))
             ,@body)))))

  (defun vr4300-x86-variants (guest)
    "for each instruction of the VR4300 model GUEST with one GPR result:
     (name variants traps), VARIANTS ((cost guards writes assume) ...) of
     the build model's tiles (nil when they cover none)"
    (let ((out nil))
      (dolist (insn (isa-insn-list guest) (nreverse out))
        (multiple-value-bind (writes v traps) (vr4300-x86-writes insn)
          (declare (ignore v))
          (when writes
            (with-vr4300-x86 (insn (if traps :all :safe))
              (push (list (insn-name insn) (vr4300-x86-search insn writes) traps) out)))))))

  (defun prove-vr4300-x86 (guest rows)
    "((name status microseconds) ...): the write of the cheapest variant of
     each row of ROWS (VR4300-X86-VARIANTS) proved equal to what the guest
     instruction writes as symexec finds it, the trap conditions apart"
    (let ((host (isel-host :x86)))
      (loop for (name variants) in rows
            for insn = (find-insn guest name)
            for fields = (mips-x86-fields insn)
            for v = (nth-value 1 (vr4300-x86-writes insn))
            when variants
              collect (multiple-value-bind (r us)
                          (timed
                            (let ((p (catch 'unprovable (host-plan-expr (cdr (first (third (first variants)))) host))))
                              (if (and (consp p) (eq (car p) :unsupported))
                                  p
                                  (prove-same `(wrap 64 ,v) `(wrap 64 ,(funcall (host-entry host :operand) :i64 p))
                                              :fields fields :isa guest))))
                        (list name r us)))))

  (defun print-vr4300-x86 (guest)
    "every VR4300 instruction with one GPR result: its cheapest variant's
     plan on the build's x86-64 model, proved; the instructions with none"
    (let ((rows (vr4300-x86-variants guest)) (*print-pretty* nil))
      (format t "~(~A~) -> x86-64 (cost model ~(~A~))~%" guest *cost-cpu*)
      (dolist (x rows)
        (let ((v (first (second x))))
          (when v
            (format t "~(~A~) [~D]~@[ when~{ ~(~A~)~}~]~@[ unless~{ ~(~A~)~}~]~%" (first x) (first v) (second v)
                    (mapcar (lambda (tr) (if (and (consp tr) (eq (car tr) 'b2i)) (second tr) tr)) (third x)))
            (dolist (w (third v))
              (format t "  ~(~A~):~{ ~(~A~)~}~%" (car w) (plan-ssa (cdr w)))))))
      (format t "~(~A~): ~D instructions with one GPR result, ~D covered~%"
              guest (length rows) (count-if #'second rows))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second rows)))
      (prove-report (format nil "~(~A~) -> x86-64" guest) (prove-vr4300-x86 guest rows))))

  ;; ---- branches -------------------------------------------------------------------

  (defun vr4300-x86-branch-writes (insn)
    "the write of a conditional branch's condition: ((:slot nnpc 32) . (b2i
     COND)), nil for another instruction"
    (let ((info (vr4300-branch-info insn)))
      (when (and info (not (eq (getf info :cond) t)))
        (list (cons (list :slot 'nnpc 32) (mips-x86-normal `(b2i ,(getf info :cond)) insn))))))

  (defun vr4300-x86-branch-variants (guest)
    "(name variants) of each conditional branch of GUEST whose condition
     (VR4300-X86-BRANCH-WRITES) the build model's tiles cover"
    (let ((out nil))
      (dolist (insn (isa-insn-list guest) (nreverse out))
        (with-vr4300-x86 (insn)
          (let ((writes (vr4300-x86-branch-writes insn)))
            (when writes
              (push (list (insn-name insn) (vr4300-x86-search insn writes)) out)))))))

  (defun prove-vr4300-x86-branches (guest rows)
    "((name status microseconds) ...): the condition plan of each branch of
     ROWS proved equal to (b2i COND)"
    (let ((host (isel-host :x86)))
      (loop for (name variants) in rows
            for insn = (find-insn guest name)
            for fields = (mips-x86-fields insn)
            when variants
              collect (multiple-value-bind (r us)
                          (timed
                            (let ((p (catch 'unprovable (host-plan-expr (cdr (first (third (first variants)))) host))))
                              (if (and (consp p) (eq (car p) :unsupported))
                                  p
                                  (prove-same `(b2i ,(getf (vr4300-branch-info insn) :cond))
                                              `(wrap 32 ,(funcall (host-entry host :operand) :i64 p))
                                              :fields fields :isa guest))))
                        (list name r us)))))

  (defun print-vr4300-x86-branches (guest)
    "each conditional branch's condition plan, proved; the ones not covered"
    (let ((rows (vr4300-x86-branch-variants guest)) (*print-pretty* nil))
      (dolist (x rows)
        (let ((v (first (second x))))
          (when v
            (format t "~(~A~) [~D]~{ ~(~A~)~}~%" (first x) (first v) (plan-ssa (cdr (first (third v))))))))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second rows)))
      (prove-report (format nil "~(~A~) -> x86-64, branch conditions" guest)
                    (prove-vr4300-x86-branches guest rows))))

  ;; ---- loads ----------------------------------------------------------------------

  (defun vr4300-x86-load-writes (insn)
    "-> the address write ((:keep 0) VA, 64 bits) and the value write ((:gpr
     rt) V, the read as (:reg 64)) of load INSN in the host's terms; nil for
     another instruction, or a load whose address is not a base register
     and an offset"
    (let ((info (vr4300-load-info insn)))
      (when (and info (vr4300-base (getf info :va)))
        (values (list (cons '(:keep 0) (mips-x86-normal `(wrap 64 ,(getf info :va)) insn)))
                (list (cons (list :gpr (getf info :dest))
                            (mips-x86-normal `(wrap 64 ,(getf info :value)) insn)))))))

  (defun vr4300-x86-load-variants (guest)
    "(name bits address-variants value-variants) of each load of GUEST
     whose plans the build model's tiles cover"
    (let ((out nil))
      (dolist (insn (isa-insn-list guest) (nreverse out))
        ;; the fields' widths bound first: the base's offset is static (VR4300-BASE)
        (with-vr4300-x86 (insn)
          (multiple-value-bind (addr value) (vr4300-x86-load-writes insn)
            (when addr
              (push (list (insn-name insn) (getf (vr4300-load-info insn) :n)
                          (vr4300-x86-search insn addr) (vr4300-x86-search insn value))
                    out)))))))

  (defun prove-vr4300-x86-loads (guest rows)
    "((name status microseconds) ...): each load's plans proved, the address
     against VA and the value against V, the loaded bits as (:reg 64)"
    (let ((host (isel-host :x86)))
      (loop for (name n avs vvs) in rows
            for insn = (find-insn guest name)
            for info = (vr4300-load-info insn)
            for fields = (mips-x86-fields insn)
            when (and avs vvs)
              append (loop for (part want vs) in (list (list "address" `(wrap 64 ,(getf info :va)) avs)
                                                        (list "value" `(wrap 64 ,(getf info :value)) vvs))
                           collect (multiple-value-bind (r us)
                                       (timed
                                         (let ((p (catch 'unprovable
                                                    (host-plan-expr (cdr (first (third (first vs)))) host))))
                                           (if (and (consp p) (eq (car p) :unsupported))
                                               p
                                               (prove-same want (funcall (host-entry host :operand) :i64 p)
                                                           :fields fields :isa guest))))
                                     (list (format nil "~(~A~) ~A" name part) r us))))))

  (defun print-vr4300-x86-loads (guest)
    "each load a block runs natively from RDRAM: its address and value plans, proved"
    (let ((rows (vr4300-x86-load-variants guest)) (*print-pretty* nil))
      (dolist (x rows)
        (destructuring-bind (name n avs vvs) x
          (when (and avs vvs)
            (format t "~(~A~) ~D bits: address~{ ~(~A~)~}; value~{ ~(~A~)~}~%" name n
                    (plan-ssa (cdr (first (third (first avs))))) (plan-ssa (cdr (first (third (first vvs)))))))))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if (lambda (x) (and (third x) (fourth x))) rows)))
      (prove-report (format nil "~(~A~) -> x86-64, loads" guest) (prove-vr4300-x86-loads guest rows)))))
