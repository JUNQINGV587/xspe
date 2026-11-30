;;;; tile.lisp - covering a guest operation with several host operations, cheapest first.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; MATCH.LISP finds a single host operation with the same meaning. Most guest
;;;; operations need several: SPU ceq is "compare, then select all-ones or
;;;; zero", andc is "not, then and". TILE covers the lane body of a guest
;;;; operation with host operation tiles:
;;;;
;;;;  - a tile is one SPIR-V operation instance on uvec4/bvec4 (its lane body
;;;;    from SPV-SEM-LAMBDA), with a lane kind for its result and each operand:
;;;;    :u32 (a 32-bit lane) or :bool (a boolean lane, 0 or 1);
;;;;  - a pattern variable may bind any subtree, which is then covered in turn
;;;;    with the operand's lane kind;
;;;;  - the guest's lane variables (registers) and immediates are free leaves of
;;;;    kind :u32 (an immediate becomes a constant operand);
;;;;  - the cheapest cover wins (*TILE-COST*: the build-time GPU cost model,
;;;;    docs/cost.md, in cost units), memoised per subtree.
;;;;
;;;; Rewrites (DEFREWRITE) are identities of the core vocabulary that let a
;;;; guest form be covered by operations of a different shape, such as
;;;; (carry-out w a b) = (b2i (< (wrap w (+ a b)) a)) for w-bit a and b. Each is
;;;; checked on sample values by tests/isel (ECL and ctil), so a wrong rule
;;;; cannot hide: COVER tries a node as written, then each rewrite of it.
;;;;
;;;; One rewrite makes conditions explicit: a guest (if TEST a b) is read as
;;;; (if (= (b2i TEST) 1) a b), the shape of SPIR-V's OpSelect on a boolean
;;;; lane, so that TEST is covered by a comparison returning a boolean lane.

(in-package :lps3.isel)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defvar *tile-cost*
    (lambda (op kind)
      ;; the build-time GPU cost model (docs/cost.md), in cost units; an
      ;; operation the model cannot run is priced out
      (let ((f (find-symbol "SPV-OP-COST-UNITS" :lps3.spirv)))
        (if (and f (fboundp f))
            (or (funcall f op (if (eq kind :bool) 'lps3.spirv::v4bool 'lps3.spirv::v4i32)) 1000000)
            1)))
    "the cost of one host operation of result lane KIND")

  (defun lane-lambda (form)
    "-> params and the single body form of the lane lambda of a VMAP or
     SPV-VMAP form, or nil"
    (when (consp form)
      (let ((lam (cond ((eq (car form) 'vmap) (third form))
                       ((string= (symbol-name (car form)) "SPV-VMAP") (fifth form)))))
        (when (and (consp lam) (eq (car lam) 'lambda) (= (length (cddr lam)) 1))
          (values (second lam) (third lam))))))

  (defun make-tile (op rtype ops rkind okinds)
    (let ((l (canon (lps3.spirv:spv-sem-lambda op rtype :ops ops))))
      (multiple-value-bind (params body) (lane-lambda (car (last (cddr l))))
        (and params (list :op op :rkind rkind :params params :okinds okinds :body body)))))

  (defvar *tiles* nil)

  (defun tiles ()
    "the tile set: integer operations on uvec4, comparisons to bvec4, selects
     and logical operations on bvec4"
    (or *tiles*
        (setq *tiles*
              (remove nil
                      (append
                       (mapcar (lambda (o)
                                 (multiple-value-bind (params body) (lane-lambda (car (last (cddr (cdr o)))))
                                   (and params (list :op (car o) :rkind :u32 :params params
                                                     :okinds (mapcar (constantly :u32) params) :body body))))
                               (spirv-int-ops))
                       (mapcar (lambda (op) (make-tile op 'lps3.spirv::v4bool '(lps3.spirv::v4i32 lps3.spirv::v4i32)
                                                       :bool '(:u32 :u32)))
                               '("OpIEqual" "OpINotEqual" "OpUGreaterThan" "OpUGreaterThanEqual"
                                 "OpULessThan" "OpULessThanEqual" "OpSGreaterThan" "OpSGreaterThanEqual"
                                 "OpSLessThan" "OpSLessThanEqual"))
                       (list (make-tile "OpSelect" 'lps3.spirv::v4i32
                                        '(lps3.spirv::v4bool lps3.spirv::v4i32 lps3.spirv::v4i32)
                                        :u32 '(:bool :u32 :u32))
                             (make-tile "OpLogicalNot" 'lps3.spirv::v4bool nil :bool '(:bool))
                             (make-tile "OpLogicalAnd" 'lps3.spirv::v4bool nil :bool '(:bool :bool))
                             (make-tile "OpLogicalOr" 'lps3.spirv::v4bool nil :bool '(:bool :bool))))))))

  (defvar *rewrites* nil "((name pattern-vars pattern replacement) ...)")

  (defmacro defrewrite (name vars pattern replacement)
    "PATTERN (over VARS) may be replaced by REPLACEMENT: an identity"
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *rewrites* (append (remove ',name *rewrites* :key #'first)
                                (list (list ',name ',vars ',pattern ',replacement))))
       ',name))

  (defun rewrites-of (expr)
    "the forms EXPR rewrites to"
    (loop for (name vars pattern replacement) in *rewrites*
          for b = (unify pattern expr vars nil)
          unless (eq b :fail)
            collect (sublis b replacement)))

  (defun explicit-conditions (form)
    "(if TEST a b) as (if (= (b2i TEST) 1) a b), recursively"
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((and (eq (car form) 'if) (= (length form) 4)
                (not (and (consp (second form)) (eq (car (second form)) '=)
                          (eql (third (second form)) 1))))
           (list 'if (list '= (list 'b2i (explicit-conditions (second form))) 1)
                 (explicit-conditions (third form)) (explicit-conditions (fourth form))))
          (t (mapcar #'explicit-conditions form))))

  (defvar *tile-source* 'tiles "a function returning the tile set")
  (defvar *bind-target* nil
    "a function (tile var kind subtree) -> the expression to cover for an
     operand bound to SUBTREE, or :reject; nil: the subtree itself")
  (defvar *leaf-p* nil
    "a function (expr kind leaves) -> true when EXPR is a free operand of
     KIND; nil: the SPU rule (registers and immediates of kind :u32)")
  (defvar *alternatives* nil
    "a function (expr kind) -> other spellings of EXPR with the same value as
     an operand of KIND (a 64-bit value is its own (wrap 64 ...)); nil: none")

  (defvar *leaf-cost* nil
    "a function (expr kind) -> what using leaf EXPR as an operand of KIND
     costs (a constant in a register must be loaded); nil: leaves are free")

  (defun cover (expr kind leaves memo)
    "-> cost and plan of the cheapest cover of EXPR as a lane of KIND; LEAVES
     are the free operands. A plan is (:leaf x) or (:op name kind plan...)."
    (let ((key (list expr kind)))
      (multiple-value-bind (hit found) (gethash key memo)
        (when found (return-from cover (values (car hit) (cdr hit)))))
      (setf (gethash key memo) (cons nil nil)) ; cycle guard
      (let ((best nil) (best-plan nil))
        (when (if *leaf-p*
                  (funcall *leaf-p* expr kind leaves)
                  (and (eq kind :u32)
                       (or (member expr leaves) (integerp expr)
                           (and (consp expr) (not (mentions-p expr leaves))
                                (not (mentions-p expr '(if)))))))
          (setq best (if *leaf-cost* (funcall *leaf-cost* expr kind) 0) best-plan (list :leaf expr)))
        (when (and (consp kind) (null best)) ; an immediate that does not fit
          (setf (gethash key memo) (cons nil nil))
          (return-from cover (values nil nil)))
        ;; a 0/1 flag as a lane: select 1 or 0 on the condition
        (when (and (eq kind :u32) (consp expr) (eq (car expr) 'b2i))
          (multiple-value-bind (c plan) (cover `(if (= ,expr 1) 1 0) kind leaves memo)
            (when (and c (or (null best) (< c best)))
              (setq best c best-plan plan))))
        (when *alternatives*
          (dolist (r (funcall *alternatives* expr kind))
            (multiple-value-bind (c plan) (cover r kind leaves memo)
              (when (and c (or (null best) (< c best)))
                (setq best c best-plan plan)))))
        (dolist (r (rewrites-of expr))
          (multiple-value-bind (c plan) (cover (simp (explicit-conditions r)) kind leaves memo)
            (when (and c (or (null best) (< c best)))
              (setq best c best-plan plan))))
        (unless (eql best 0)
          (dolist (tile (funcall *tile-source*))
            (when (equal (getf tile :rkind) kind)
              (let ((b (unify (getf tile :body) expr (getf tile :params) nil)))
                (unless (eq b :fail)
                  (let ((total (funcall *tile-cost* (getf tile :op) (getf tile :rkind))) (plans nil) (ok t))
                    (loop for p in (getf tile :params) for k in (getf tile :okinds)
                          while ok
                          do (let* ((sub (assoc p b))
                                    (target (and sub (if *bind-target*
                                                         (funcall *bind-target* tile p k (cdr sub))
                                                         (cdr sub)))))
                               (if (or (null sub) (eq target :reject))
                                   (setq ok nil)
                                   (multiple-value-bind (c plan) (cover target k leaves memo)
                                     (if c (progn (incf total c) (push plan plans)) (setq ok nil))))))
                    (when (and ok (or (null best) (< total best)))
                      (setq best total best-plan
                            (list* :op (getf tile :op) kind (getf tile :okinds) (nreverse plans))))))))))
        (setf (gethash key memo) (cons best best-plan))
        (values best best-plan))))

  (defun plan-ssa (plan)
    "a plan as SSA: ((%n op operand...) ...), operands being %m or leaves"
    (let ((out nil) (n 0))
      (labels ((emit (p)
                 (if (eq (car p) :leaf)
                     (second p)
                     (let ((args (mapcar #'emit (cddddr p)))
                           (v (intern (format nil "%~D" (incf n)) :lps3.isel)))
                       (push (list* v (second p) args) out)
                       v))))
        (emit plan)
        (nreverse out))))

  (defun spu-tilings ()
    "for each SPU 32-bit lane map: (name cost ssa) or (name nil nil)"
    (let ((out nil))
      (dolist (insn (isa-insn-list 'lps3.spu::spu))
        (let* ((body (mapcar #'canon (insn-body insn)))
               (fields (mapcar #'first (insn-fields insn)))
               (form (and (= (length body) 1) (car body))))
          (when (and (consp form) (eq (car form) 'setf) (equal (car (second form)) :reg)
                     (bitwise-as-lanes (third form)))
            (setq form (list 'setf (second form) (bitwise-as-lanes (third form)))))
          (when (and (consp form) (eq (car form) 'setf) (equal (car (second form)) :reg)
                     (vmap-parts (third form)) (= (first (vmap-parts (third form))) 32))
            (destructuring-bind (w params body args)
                (vmap-parts (lift-immediates (third form) fields
                                             (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))))
              (declare (ignore w))
              (multiple-value-bind (cost plan)
                  (cover (explicit-conditions body) :u32 params (make-hash-table :test 'equal))
                (let ((ssa (and cost (plan-ssa plan))))
                  ;; lane variables back to the guest operands
                  (push (list (insn-name insn) cost
                              (sublis (mapcar #'cons params args) ssa)
                              (and cost (sublis-leaves (mapcar #'cons params args) plan)))
                        out)))))))
      (nreverse out)))

  (defun sublis-leaves (alist plan)
    (if (eq (car plan) :leaf)
        (list :leaf (sublis alist (second plan)))
        (list* (first plan) (second plan) (third plan) (fourth plan)
               (mapcar (lambda (p) (sublis-leaves alist p)) (cddddr plan)))))

  ;; ---- verification: run the guest instruction and the plan on samples ----

  (defvar *seed* 12345)
  (defun rnd (bits)
    "a deterministic pseudo-random integer of BITS bits (ECL and ctil agree)"
    (let ((r 0))
      (loop for i below (ceiling bits 31)
            do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                     r (logior (ash r 31) *seed*)))
      (ldb (byte bits 0) r)))

  (defun kind-type (k) (if (eq k :bool) 'lps3.spirv::v4bool 'lps3.spirv::v4i32))

  (defvar *op-fns* nil)
  (defun op-fn (op rkind okinds)
    (let ((key (list op rkind okinds)))
      (or (cdr (assoc key *op-fns* :test #'equal))
          (let ((f (eval (list 'function
                               (lps3.spirv:spv-sem-lambda op (kind-type rkind)
                                                          :ops (mapcar #'kind-type okinds))))))
            (push (cons key f) *op-fns*)
            f))))

  (defun eval-leaf (x regs fields)
    (cond ((integerp x) (vsplat 32 x))
          ((and (consp x) (eq (car x) :reg)) (cdr (assoc (cdr (assoc (second x) fields)) regs)))
          (t (eval `(let ,(mapcar (lambda (f) (list (car f) (cdr f))) fields) ,x)))))

  (defun eval-plan (plan regs fields)
    (if (eq (car plan) :leaf)
        (eval-leaf (second plan) regs fields)
        (apply (op-fn (second plan) (third plan) (fourth plan))
               (mapcar (lambda (p) (eval-plan p regs fields)) (cddddr plan)))))

  (defun verify-spu (name plan samples)
    "the number of SAMPLES on which PLAN computes what SPU instruction NAME does"
    (let* ((insn (find-insn 'lps3.spu::spu name)) (ok 0))
      (dotimes (s samples ok)
        (let* ((fields (mapcar (lambda (f)
                                 (cons (first f)
                                       (let ((nm (symbol-name (first f))))
                                         (cond ((string= nm "RT") 3) ((string= nm "RA") 1)
                                               ((string= nm "RB") 2) ((string= nm "RC") 4)
                                               (t (rnd (third f)))))))
                               (insn-fields insn)))
               (regs (loop for r from 1 to 4 collect (cons r (rnd 128))))
               ;; every other sample, rb = ra: equal operands (compares, carries)
               (regs (if (oddp s)
                         (mapcar (lambda (r) (if (= (car r) 2) (cons 2 (cdr (assoc 1 regs))) r)) regs)
                         regs))
               (cpu (lps3.spu:make-spu)))
          (dolist (r regs) (setf (aref (lps3.spu:spu-gpr cpu) (car r)) (cdr r)))
          (funcall (insn-fn insn) cpu
                   (apply #'isa-encode 'lps3.spu::spu name
                          (loop for f in fields
                                append (list (intern (symbol-name (car f)) :keyword) (cdr f)))))
          (when (= (aref (lps3.spu:spu-gpr cpu) 3) (eval-plan plan regs fields))
            (incf ok))))))

  (defun print-spu-tilings (&optional (samples 0))
    "the coverings; with SAMPLES, each is also checked against the SPU on
     that many random inputs"
    (let ((ts (spu-tilings)) (*print-pretty* nil))
      (dolist (x ts)
        (when (second x)
          (format t "~(~A~) [~D]~{ ~S~}~@[ verified ~A~]~%" (first x) (second x) (third x)
                  (and (> samples 0) (format nil "~D/~D" (verify-spu (first x) (fourth x) samples) samples)))))
      (format t "spu: ~D 32-bit lane maps, ~D covered by SPIR-V operations~%"
              (length ts) (count-if #'second ts))
      (format t "not covered:~{ ~(~A~)~}~%" (mapcar #'first (remove-if #'second ts))))))

;;; ---- the rewrites --------------------------------------------------------------

;; the carry out of a w-bit addition: the wrapped sum is below an operand
(defrewrite carry-out-compare (w a b)
  (carry-out w a b)
  (b2i (< (wrap w (+ a b)) a)))

;; PowerPC's subtract-from: ~a + b + 1 = b - a (modulo 2^w, for any a)
(defrewrite complement-add-is-sub (w a b)
  (wrap w (+ (lognot a) b 1))
  (wrap w (- b a)))

;; negation: ~a + 1 = -a (modulo 2^w)
(defrewrite complement-inc-is-neg (w a)
  (wrap w (+ (lognot a) 1))
  (wrap w (- a)))

;; the same with the complement already a w-bit value (the normal form keeps
;; a same-width wrap: it marks a register value)
(defrewrite wrapped-complement-add-is-sub (w a b)
  (wrap w (+ (wrap w (lognot a)) b 1))
  (wrap w (- b a)))

(defrewrite wrapped-complement-inc-is-neg (w a)
  (wrap w (+ (wrap w (lognot a)) 1))
  (wrap w (- a)))
