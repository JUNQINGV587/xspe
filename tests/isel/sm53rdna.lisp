;;;; sm53rdna.lisp - SM53's integer instructions on the ROCm host's RDNA tiles (isel_sm53rdna).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; SM53's integer instructions on RDNA's VALU tiles through the generic
;;;; front (src/isel/front.lisp, the :rdna-scalar host of src/isel/rdna.lisp):
;;;; ctil solves each plan from the two descriptions, SM53's (src/isa/sm53)
;;;; and RDNA's (src/isa/rdna/sem.lisp, read from AMD's guide and checked on
;;;; the device by rdna_sem_gpu), with no pair code, as isel_sm53spv does onto
;;;; SPIR-V. Each plan is checked on samples and each write proved by SAT;
;;;; the instructions with no plan are counted by their reason.
(in-package :isel)

(defparameter *isa* 'isa.sm53::sm53)
(defparameter *host* (isel-host :rdna-scalar))

;; 1. The tiles: RDNA's integer VALU opcodes, each with its lane body from its semantics.
(let ((tiles (rdna-tiles)) (*print-pretty* nil))
  (format t "rdna tiles: ~D (~D to a lane, ~D to a mask bit)~%" (length tiles)
          (count :u32 tiles :key (lambda (x) (getf x :rkind)))
          (count :bool tiles :key (lambda (x) (getf x :rkind))))
  (dolist (x tiles)
    (format t "~A ~(~S~) ~(~S~) [~D]: ~S~%" (getf x :op) (getf x :rkind) (getf x :okinds)
            (rdna-tile-cost (getf x :op) (getf x :rkind)) (getf x :body))))

;; 1b. The guest view is one for both GPU hosts (src/isel/host-gpu.lisp): the two tables name the same functions.
(format t "guest view shared with :spv-scalar:~{ ~(~A~)~}~%"
        (loop for k in '(:leaf-p :alternatives :write-kind :operand)
              collect (if (eq (host-entry *host* k) (host-entry (isel-host :spv-scalar) k)) k
                          (error "the ROCm and SPIR-V tables differ in ~S" k))))

;; 2. The plans of every integer encoding: 8 samples each, then each write proved.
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
    isa.sm53::p2r-r isa.sm53::p2r-c isa.sm53::p2r-i isa.sm53::r2p-r isa.sm53::r2p-c isa.sm53::r2p-i))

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
;; each proof's status; an unsupported one's reason to its colon (the rest can hold a gensym)
(let ((rows (prove-guest-tilings *isa* *host* *tilings*)) (counts nil))
  (dolist (row rows)
    (destructuring-bind (name r us) row
      (declare (ignore us))
      (let ((why (and (eq (car r) :unsupported) (stringp (second r))
                      (subseq (second r) 0 (or (position #\: (second r)) (length (second r)))))))
        (format t "~(~A~): ~(~A~)~@[ (~A)~]~%" name (car r) why)
        (incf (getf counts (car r) 0)))))
  (format t "sm53 on rdna: ~D coverings~{, ~(~A~) ~D~}~%" (length rows) counts))

;; 3. The report: the encodings with a plan, and the others by their reason (isel_sm53spv's).
(let ((front (guest-front *isa* *host*)) (rows nil))
  (dolist (x *tilings*)
    (let* ((insn (find-insn *isa* (car x)))
           (variants (funcall front insn))
           (reason (cond ((some #'third (cdr x)) :covered)
                         ((cdr x) :no-write)
                         ((null variants) :front-fails)
                         (t :no-cover))))
      (push (cons reason (car x)) rows)))
  (dolist (r '(:covered :no-write :front-fails :no-cover))
    (let ((names (mapcar #'cdr (remove r rows :key #'car :test-not #'eq))))
      (format t "~(~A~): ~D~{ ~(~A~)~}~%" r (length names) (sort (copy-list names) #'string<)))))

;; 4. Mutants: one encoding's plan (its first that writes) against another's meaning must be refuted.
(dolist (m '((isa.sm53::shf-li . isa.sm53::shf-ri) (isa.sm53::shl-i . isa.sm53::shr-i)))
  (let ((v (find-if #'third (cdr (assoc (car m) *tilings*)))))
    (format t "~(~A~)'s plan as ~(~A~): ~(~A~)~%" (car m) (cdr m)
            (if v (car (prove-guest-variant *isa* *host* (cdr m) v)) :no-plan))))
