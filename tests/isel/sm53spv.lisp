;;;; sm53spv.lisp - SM53's integer instructions on SPIR-V's scalar tiles (isel_sm53spv).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SM53's integer instructions on SPIR-V's scalar tiles through the generic
;;;; front (src/isel/front.lisp, the :spv-scalar host of src/isel/spv.lisp):
;;;; ctil solves each plan from the two descriptions, with no pair code (step
;;;; 9's rule). Each plan is checked on samples and each write proved by SAT;
;;;; the instructions with no plan are counted by their reason.
(in-package :isel)

(defparameter *isa* 'isa.sm53::sm53)
(defparameter *host* (isel-host :spv-scalar))

;; 1. The scalar tiles: the vector tiles' operations on one lane.
(let ((tiles (spv-scalar-int-tiles)) (*print-pretty* nil))
  (format t "scalar tiles: ~D (~D on uint, ~D to bool)~%" (length tiles)
          (count :u32 tiles :key (lambda (x) (getf x :rkind)))
          (count :bool tiles :key (lambda (x) (getf x :rkind))))
  (dolist (op '("OpIAdd" "OpShiftRightArithmetic" "OpSLessThan" "OpSelect" "OpLogicalNotEqual"))
    (let ((x (find op tiles :key (lambda (x) (getf x :op)) :test #'equal)))
      (format t "~A ~(~S~) ~(~S~): ~S~%" op (getf x :rkind) (getf x :okinds) (getf x :body)))))

;; 1b. The storage-buffer window's word load and store, from the DEFSPVs of
;;     OpShiftRightLogical, OpAccessChain, OpLoad and OpStore (isa/spirv/mem.lisp).
(let ((*print-pretty* nil))
  (dolist (x (spv-window-tiles))
    (format t "window ~A ~(~S~): ~S~%  from ~S~%" (car (last (getf x :op))) (getf x :rkind)
            (getf x :body) (getf x :spec)))
  ;; the operands as registers for the prover
  (destructuring-bind (load store) (sublis '((addr . (:reg a)) (value . (:reg b))) (spv-window-tiles))
    (format t "the load's body is its composed meaning: ~(~A~)~%"
            (car (prove-same (getf load :spec) (getf load :body))))
    (format t "the store's: ~(~A~)~%" (car (prove-store-same (getf store :spec) (getf store :body))))
    (format t "a load at the byte address, not its word (false): ~(~A~)~%"
            (car (prove-same (getf load :spec) '(x86-mem 32 (wrap 32 (:reg a))))))))

;; 2. The plans of every integer encoding, and of LDG and STG through the window:
;;    8 samples each, then each write proved.
(defparameter *names*
  '(isa.sm53::iadd-r isa.sm53::iadd-c isa.sm53::iadd-i isa.sm53::iadd32i
    isa.sm53::iadd3-r isa.sm53::iadd3-c isa.sm53::iadd3-i
    isa.sm53::lop-r isa.sm53::lop-c isa.sm53::lop-i isa.sm53::lop32i
    isa.sm53::lop3-r isa.sm53::lop3-c isa.sm53::lop3-i
    isa.sm53::mov-r isa.sm53::mov-c isa.sm53::mov-i isa.sm53::mov32i
    isa.sm53::sel-r isa.sm53::sel-c isa.sm53::sel-i
    isa.sm53::isetp-r isa.sm53::isetp-c isa.sm53::isetp-i isa.sm53::iset-r isa.sm53::iset-c isa.sm53::iset-i
    isa.sm53::imnmx-r isa.sm53::imnmx-c isa.sm53::imnmx-i
    isa.sm53::shl-r isa.sm53::shl-c isa.sm53::shl-i isa.sm53::shr-r isa.sm53::shr-c isa.sm53::shr-i
    isa.sm53::bfe-r isa.sm53::bfe-c isa.sm53::bfe-i
    isa.sm53::bfi-r isa.sm53::bfi-rc isa.sm53::bfi-cr isa.sm53::bfi-i
    isa.sm53::iscadd-r isa.sm53::iscadd-c isa.sm53::iscadd-i isa.sm53::iscadd32i
    isa.sm53::popc-r isa.sm53::popc-c isa.sm53::popc-i isa.sm53::flo-r isa.sm53::flo-c isa.sm53::flo-i
    isa.sm53::imul-r isa.sm53::imul-c isa.sm53::imul-i isa.sm53::imul32i
    isa.sm53::imad-r isa.sm53::imad-rc isa.sm53::imad-cr isa.sm53::imad-i isa.sm53::imad32i
    isa.sm53::xmad-r isa.sm53::xmad-rc isa.sm53::xmad-cr isa.sm53::xmad-i
    isa.sm53::lea-lr isa.sm53::lea-lc isa.sm53::lea-li isa.sm53::lea-hr isa.sm53::lea-hc
    isa.sm53::shf-lr isa.sm53::shf-li isa.sm53::shf-rr isa.sm53::shf-ri
    isa.sm53::prmt-r isa.sm53::prmt-rc isa.sm53::prmt-cr isa.sm53::prmt-i
    isa.sm53::icmp-r isa.sm53::icmp-rc isa.sm53::icmp-cr isa.sm53::icmp-i
    isa.sm53::i2i-r isa.sm53::i2i-c isa.sm53::i2i-i
    isa.sm53::pset isa.sm53::psetp isa.sm53::cset isa.sm53::csetp
    isa.sm53::p2r-r isa.sm53::p2r-c isa.sm53::p2r-i isa.sm53::r2p-r isa.sm53::r2p-c isa.sm53::r2p-i
    isa.sm53::ldg isa.sm53::stg))

(defparameter *tilings* (guest-search *isa* *host* :names *names*))

(with-isel-host (*host*)
  (let ((*print-pretty* nil) (*prove-isa* *isa*))
    (dolist (x *tilings*)
      (dolist (v (cdr x))
        (destructuring-bind (cost guards writes assume) v
          (declare (ignore assume))
          (format t "~(~A~) [~D]" (first x) cost)
          (loop for w in writes for steps in (writes-ssa writes #'write-kind)
                do (format t " ~S: ~D steps" (car w) (length steps)))
          (when guards (format t " when ~D guards" (length guards)))
          (multiple-value-bind (ok n) (verify-guest-variant *isa* *host* (first x) v 8)
            (format t " verified ~D/~D" ok n))
          (terpri))))))
;; each proof's status; an unsupported one's reason to its colon (the rest
;; can hold a gensym, which changes from build to build)
(let ((rows (prove-guest-tilings *isa* *host* *tilings*)) (counts nil))
  (dolist (row rows)
    (destructuring-bind (name r us) row
      (declare (ignore us))
      (let ((why (and (eq (car r) :unsupported) (stringp (second r))
                      (subseq (second r) 0 (or (position #\: (second r)) (length (second r)))))))
        (format t "~(~A~): ~(~A~)~@[ (~A)~]~%" name (car r) why)
        (incf (getf counts (car r) 0)))))
  (format t "sm53 on spv: ~D coverings~{, ~(~A~) ~D~}~%" (length rows) counts))

;; 3. The report: the encodings with a plan, and the others by their reason.
;;    The front refuses an instruction whose effects it cannot read (FAIL),
;;    the cover one whose writes no tiles give (NO COVER); a variant a body
;;    refuses (RAISE :NOT-DESCRIBED) has its own plan, the write of EXC.
(let ((front (guest-front *isa* *host*)) (rows nil))
  (dolist (x *tilings*)
    (let* ((insn (find-insn *isa* (car x)))
           (variants (funcall front insn))
           ;; COVERED: a plan writes a register; NO-WRITE: only plans that write nothing (RZ)
           (reason (cond ((some #'third (cdr x)) :covered)
                         ((cdr x) :no-write)
                         ((null variants) :front-fails)
                         (t :no-cover))))
      (push (cons reason (car x)) rows)))
  (dolist (r '(:covered :no-write :front-fails :no-cover))
    (let ((names (mapcar #'cdr (remove r rows :key #'car :test-not #'eq))))
      (format t "~(~A~): ~D~{ ~(~A~)~}~%" r (length names) (sort (copy-list names) #'string<)))))

;; 4. Mutants: one encoding's plan (its first that writes) against another's
;;    meaning must be refuted.
(dolist (m '((isa.sm53::shf-li . isa.sm53::shf-ri) (isa.sm53::popc-r . isa.sm53::flo-r)))
  (let ((v (find-if #'third (cdr (assoc (car m) *tilings*)))))
    (format t "~(~A~)'s plan as ~(~A~): ~(~A~)~%" (car m) (cdr m)
            (if v (car (prove-guest-variant *isa* *host* (cdr m) v)) :no-plan))))
