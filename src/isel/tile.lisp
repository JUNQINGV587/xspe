;;;; tile.lisp - covering a guest operation with several host operations, cheapest first.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Method: costed tree tiling [BURS88], dynamic programming [AGT89], rewrites as
;;;; equality axioms [DENALI02]; see docs/refs.md.
;;;;
;;;; MATCH.LISP finds a single host operation with the same meaning. Most guest
;;;; operations need several ("compare, then select all-ones or zero", "not,
;;;; then and"). COVER covers the body of a guest operation with host
;;;; operation tiles, which a pair's front-end (src/isel/<guest><host>.lisp)
;;;; supplies:
;;;;
;;;;  - a tile is one host operation instance: its body (an expression over
;;;;    its operands, in the core vocabulary), a kind for its result and for
;;;;    each operand (a lane kind such as :u32 or :bool, a register kind such
;;;;    as :i64, an immediate's range);
;;;;  - a pattern variable may bind any subtree, which is then covered in turn
;;;;    with the operand's kind;
;;;;  - the guest's registers and immediates are free leaves (an immediate
;;;;    becomes a constant operand);
;;;;  - the cheapest cover wins (*TILE-COST*: the build-time cost model of the
;;;;    host, docs/cost.md, in cost units), memoised per subtree.
;;;;
;;;; Rewrites (DEFREWRITE) are identities of the core vocabulary that let a
;;;; guest form be covered by operations of a different shape, such as
;;;; (carry-out w a b) = (b2i (< (wrap w (+ a b)) a)) for w-bit a and b. Each is
;;;; checked on sample values by tests/isel (ECL and ctil), so a wrong rule
;;;; cannot hide: COVER tries a node as written, then each rewrite of it.
;;;;
;;;; One rewrite makes conditions explicit: a guest (if TEST a b) is read as
;;;; (if (= (b2i TEST) 1) a b), the shape of a select on a boolean lane, so
;;;; that TEST is covered by a comparison returning a boolean lane.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defvar *tile-cost* (lambda (op kind) (declare (ignore op kind)) 1)
    "the cost of one host operation of result KIND (a pair binds its host's
     cost model)")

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

  (defvar *tile-source* (lambda () nil) "a function returning the tile set (a pair binds its own)")
  (defvar *bind-target* nil
    "a function (tile var kind subtree) -> the expression to cover for an
     operand bound to SUBTREE, or :reject; nil: the subtree itself")
  (defvar *leaf-p* nil
    "a function (expr kind leaves) -> true when EXPR is a free operand of
     KIND; nil: lane leaves and immediates of kind :u32")
  (defvar *alternatives* nil
    "a function (expr kind) -> other spellings of EXPR with the same value as
     an operand of KIND (a 64-bit value is its own (wrap 64 ...)); nil: none")

  (defvar *static-p* nil
    "a function (expr) -> true when EXPR is known when a guest instruction is
     translated (built of its fields); nil: nothing is. A (if TEST a b) whose
     TEST is static is covered as (:static TEST plan-a plan-b): the emitter
     decides, and a branch with no cover (nil) makes the instruction not
     native when it is the one taken")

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
        ;; a choice made when the instruction is translated
        (when (and (null best) *static-p* (consp expr) (eq (car expr) 'if) (= (length expr) 4)
                   (funcall *static-p* (second expr)))
          (multiple-value-bind (ca pa) (cover (third expr) kind leaves memo)
            (multiple-value-bind (cb pb) (cover (fourth expr) kind leaves memo)
              (let ((c (and (or ca cb) (max (or ca 0) (or cb 0)))))
                (setf (gethash key memo) (cons c (and c (list :static (second expr) pa pb))))
                (return-from cover (values c (and c (list :static (second expr) pa pb))))))))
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

  (defun plan-children (plan)
    "the sub-plans of PLAN: a form's operands, a static choice's branches"
    (case (car plan)
      (:leaf nil)
      (:static (remove nil (cddr plan)))
      (t (cddddr plan))))

  (defun plan-ssa (plan)
    "a plan as SSA: ((%n op operand...) ...), operands being %m or leaves; a
     static choice is (%n :static test %a %b), a branch with no cover nil"
    (let ((out nil) (n 0))
      (labels ((emit (p)
                 (cond ((null p) nil)
                       ((eq (car p) :leaf) (second p))
                       ((eq (car p) :static)
                        (let* ((a (emit (third p))) (b (emit (fourth p)))
                               (v (intern (format nil "%~D" (incf n)) :isel)))
                          (push (list v :static (second p) a b) out)
                          v))
                       (t
                        (let ((args (mapcar #'emit (cddddr p)))
                              (v (intern (format nil "%~D" (incf n)) :isel)))
                          (push (list* v (second p) args) out)
                          v)))))
        (emit plan)
        (nreverse out))))

  (defun plan-ops (plan)
    "the host operations of PLAN, in post order (both branches of a static choice)"
    (cond ((null plan) nil)
          ((eq (car plan) :leaf) nil)
          ((eq (car plan) :static) (append (plan-ops (third plan)) (plan-ops (fourth plan))))
          (t (append (mapcan #'plan-ops (cddddr plan)) (list (second plan))))))

  (defun plan-static-guards (plan)
    "the conditions under which PLAN has a cover: for each static choice with
     a missing branch, along the choices that lead to it"
    (let ((out nil))
      (labels ((walk (p path)
                 (when (and p (eq (car p) :static))
                   (let ((c (second p)))
                     (cond ((null (third p)) (push (if path `(or (not (and ,@path)) (not ,c)) `(not ,c)) out))
                           ((null (fourth p)) (push (if path `(or (not (and ,@path)) ,c) c) out)))
                     (walk (third p) (cons c path))
                     (walk (fourth p) (cons `(not ,c) path))))
                 (when (and p (not (member (car p) '(:leaf :static))))
                   (dolist (q (cddddr p)) (walk q path)))))
        (walk plan nil))
      (nreverse out)))

  (defun sublis-leaves (alist plan)
    (cond ((null plan) nil)
          ((eq (car plan) :leaf) (list :leaf (sublis alist (second plan))))
          ((eq (car plan) :static)
           (list :static (sublis alist (second plan)) (sublis-leaves alist (third plan))
                 (sublis-leaves alist (fourth plan))))
          (t (list* (first plan) (second plan) (third plan) (fourth plan)
                    (mapcar (lambda (p) (sublis-leaves alist p)) (cddddr plan))))))

  ;; ---- verification: run the guest instruction and the plan on samples ----

  (defvar *seed* 12345)
  (defun rnd (bits)
    "a deterministic pseudo-random integer of BITS bits (ECL and ctil agree)"
    (let ((r 0))
      (loop for i below (ceiling bits 31)
            do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                     r (logior (ash r 31) *seed*)))
      (ldb (byte bits 0) r))))

;;; ---- the rewrites --------------------------------------------------------------

;; the carry out of a w-bit addition: the wrapped sum is below an operand
(defrewrite carry-out-compare (w a b)
  (carry-out w a b)
  (b2i (< (wrap w (+ a b)) a)))

;; subtract-from: ~a + b + 1 = b - a (modulo 2^w, for any a)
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
