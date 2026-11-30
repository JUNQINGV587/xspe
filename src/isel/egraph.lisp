;;;; egraph.lisp - equality saturation over the core primitives.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; WIP (docs/handoff/meta.md): not loaded by any build or test yet. It
;;;; saturates small expressions (subf's ~a + b + 1 finds b - a in 4 rounds,
;;;; ~25 ms a round), but an expression the size of rlwinm's does not finish
;;;; in minutes: matching every axiom against every class each round is too
;;;; slow in ctil's evaluator. Load it by hand after prove.lisp.
;;;;
;;;; Method: e-graphs and equality saturation [TATE09] [EGG21], after ucas
;;;; 7677671a src/egraph.c (docs/refs.md, docs/meta.md).
;;;;
;;;; An e-graph holds an expression as classes of equal terms. An e-node is
;;;; an operation on classes, (op class...), or a leaf kept whole, (:leaf
;;;; x): an integer, a field, a guest register (:reg r). Axioms (DEFAXIOM,
;;;; and every DEFREWRITE of tile.lisp) are applied to every match in every
;;;; class: the other side is added and its class merged with the matched
;;;; one; then the classes are closed under congruence (two nodes with the
;;;; same operation on the same classes are one class). Saturation stops
;;;; when a round adds nothing, or at the node or round limit.
;;;;
;;;; Three analyses ride along, as in egg:
;;;;  - a class's constant value, when a node of it folds (constant
;;;;    folding: the class gets the integer leaf);
;;;;  - "static": the class's value depends on instruction fields and
;;;;    constants only, so a translator computes it when it translates (an
;;;;    immediate, a mask);
;;;;  - an unsigned width bound (UWIDTH of match.lisp, per class): (wrap w c)
;;;;    is c when c is known to fit w bits.
;;;;
;;;; Nothing here must be right for results to be right: whatever the
;;;; search extracts is proved by prove.lisp before it is used. Axioms only
;;;; steer, so a wrong axiom costs search time, never correctness (and
;;;; tests/isel/synth.lisp proves each axiom at the widths it is used at).

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(defaxiom eg-new eg-add eg-saturate eg-find eg-classes eg-best-term eg-static-p
            eg-const eg-stats *axioms*))

  ;; ---- axioms ------------------------------------------------------------------

  (defvar *axioms* nil "((name vars lhs rhs when-fn) ...): equalities for saturation")

  (defmacro defaxiom (name vars lhs rhs &key when both)
    "LHS = RHS for every value of VARS where WHEN (a test over the VARS that
     are constants, others nil) holds; BOTH: also used right to left"
    `(eval-when (:compile-toplevel :load-toplevel :execute)
       (setq *axioms*
             (append (remove-if (lambda (a) (member (first a) '(,name ,(intern (format nil "~A<" name)))))
                                *axioms*)
                     (list (list ',name ',vars ',lhs ',rhs
                                 ,(and when `(lambda ,vars (declare (ignorable ,@vars)) ,when))))
                     ,(and both
                           `(list (list ',(intern (format nil "~A<" name)) ',vars ',rhs ',lhs
                                        ,(and when `(lambda ,vars (declare (ignorable ,@vars)) ,when)))))))
       ',name))

  ;; ---- the graph --------------------------------------------------------------

  (defstruct (egraph (:conc-name eg-))
    (memo (make-hash-table :test 'equal))   ; node -> class
    (parent (make-hash-table))              ; class -> class (union-find)
    (nodes (make-hash-table))               ; root class -> its nodes
    (konst (make-hash-table))               ; root class -> integer
    (static (make-hash-table))              ; root class -> t
    (uw (make-hash-table))                  ; root class -> unsigned width bound
    (next 0)
    (count 0)                               ; nodes added
    (fields nil)                            ; alist: field symbol -> width
    (reg-width 64))

  (defun eg-new (&key fields (reg-width 64))
    (make-egraph :fields fields :reg-width reg-width))

  (defun eg-find (g c)
    (let ((p (gethash c (eg-parent g))))
      (if (or (null p) (= p c)) c
          (let ((r (eg-find g p))) (setf (gethash c (eg-parent g)) r) r))))

  (defun eg-canon (g node)
    (if (eq (car node) :leaf) node (cons (car node) (mapcar (lambda (c) (eg-find g c)) (cdr node)))))

  (defun eg-classes (g)
    "the root classes"
    (let ((out nil))
      (maphash (lambda (k v) (declare (ignore v)) (when (= (eg-find g k) k) (push k out))) (eg-nodes g))
      (sort out #'<)))

  (defun eg-class-nodes (g c) (gethash (eg-find g c) (eg-nodes g)))
  (defun eg-const (g c) (gethash (eg-find g c) (eg-konst g)))
  (defun eg-static-p (g c) (gethash (eg-find g c) (eg-static g)))

  (defun leaf-static-p (g x)
    (or (integerp x) (and (symbolp x) (assoc x (eg-fields g)))))

  (defun eg-add-node (g node)
    (let* ((node (eg-canon g node)) (hit (gethash node (eg-memo g))))
      (if hit
          (eg-find g hit)
          (let ((c (eg-next g)))
            (incf (eg-next g))
            (incf (eg-count g))
            (setf (gethash node (eg-memo g)) c
                  (gethash c (eg-parent g)) c
                  (gethash c (eg-nodes g)) (list node))
            (eg-analyse-node g c node)
            c))))

  (defun eg-add (g x)
    "the class of term X; (:class c) in X is class c"
    (cond ((and (consp x) (eq (car x) :class)) (eg-find g (second x)))
          ((or (atom x) (eq (car x) :reg) (eq (car x) 'quote) (not (symbolp (car x))))
           (eg-add-node g (cons :leaf x)))
          (t (eg-add-node g (cons (car x) (mapcar (lambda (y) (eg-add g y)) (cdr x)))))))

  (defun eg-union (g a b)
    "merge the classes of A and B; -> t when they were apart"
    (let ((a (eg-find g a)) (b (eg-find g b)))
      (unless (= a b)
        (when (< b a) (rotatef a b))         ; the older class stays the root
        (setf (gethash b (eg-parent g)) a
              (gethash a (eg-nodes g)) (append (gethash a (eg-nodes g)) (gethash b (eg-nodes g))))
        (remhash b (eg-nodes g))
        (let ((ka (gethash a (eg-konst g))) (kb (gethash b (eg-konst g))))
          (when (and kb (not ka)) (setf (gethash a (eg-konst g)) kb)))
        (when (gethash b (eg-static g)) (setf (gethash a (eg-static g)) t))
        (let ((wa (gethash a (eg-uw g))) (wb (gethash b (eg-uw g))))
          (when (and wb (or (null wa) (< wb wa))) (setf (gethash a (eg-uw g)) wb)))
        t)))

  ;; ---- analyses ------------------------------------------------------------------

  (defparameter *foldable* '(+ - * logand logior logxor lognot ash ldb byte 1+ 1-
                             = /= < > <= >= min max abs integer-length logcount if not))

  (defparameter *foldable-core* '("WRAP" "SEXT" "BSWAP" "ROTL" "ROTR" "CLZ" "CTZ" "POPCNT" "B2I")
    "core forms folded by evaluating them (their arguments all constants)")

  (defun node-uwidth (g node)
    (let ((op (car node)) (args (cdr node)))
      (flet ((uw (c) (gethash (eg-find g c) (eg-uw g)))
             (k (c) (gethash (eg-find g c) (eg-konst g))))
        (cond ((eq op :leaf)
               (let ((x args))
                 (cond ((and (integerp x) (>= x 0)) (integer-length x))
                       ((and (consp x) (eq (car x) :reg)) (eg-reg-width g))
                       ((and (symbolp x) (assoc x (eg-fields g))) (cdr (assoc x (eg-fields g))))
                       (t nil))))
              ((and (member (symbol-name op) '("WRAP" "BSWAP" "MEM-READ" "X86-MEM" "CLZ" "POPCNT") :test #'string=)
                    (k (first args)) (>= (k (first args)) 0))
               (let ((n (k (first args))))
                 (if (member (symbol-name op) '("CLZ" "POPCNT") :test #'string=) (integer-length n) n)))
              ((eq op 'ldb)
               (let ((spec (eg-class-nodes g (first args))))
                 (loop for n in spec
                       when (and (eq (car n) 'byte) (k (second n)))
                         return (k (second n)))))
              ((string= (symbol-name op) "B2I") 1)
              ((eq op 'logand) (let ((ws (remove nil (mapcar #'uw args)))) (and ws (reduce #'min ws))))
              ((member op '(logior logxor))
               (let ((ws (mapcar #'uw args))) (and (every #'identity ws) (reduce #'max ws))))
              ((and (eq op 'ash) (k (second args)) (uw (first args)))
               (max 0 (+ (uw (first args)) (k (second args)))))
              (t nil)))))

  (defun eg-analyse-node (g c node)
    (let ((args (cdr node)))
      ;; static
      (when (if (eq (car node) :leaf)
                (leaf-static-p g args)
                (every (lambda (a) (eg-static-p g a)) args))
        (setf (gethash c (eg-static g)) t))
      ;; constant
      (cond ((and (eq (car node) :leaf) (integerp args)) (setf (gethash c (eg-konst g)) args))
            ((and (not (eq (car node) :leaf))
                  (or (member (car node) *foldable*)
                      (member (symbol-name (car node)) *foldable-core* :test #'string=))
                  (every (lambda (a) (eg-const g a)) args))
             (let ((v (catch 'fold
                        (eval-fold (car node) (mapcar (lambda (a) (eg-const g a)) args)))))
               (when (integerp v) (setf (gethash c (eg-konst g)) v)))))
      ;; width
      (let ((w (node-uwidth g node)) (old (gethash c (eg-uw g))))
        (when (and w (or (null old) (< w old))) (setf (gethash c (eg-uw g)) w)))))

  (defun eval-fold (op vals)
    (cond ((eq op 'byte) (throw 'fold nil))
          ((and (eq op 'ash) (> (abs (second vals)) 1024)) (throw 'fold nil))
          ((member op '(= /= < > <= >= not if)) (throw 'fold nil))
          (t (eval (cons op vals)))))

  ;; ---- matching -------------------------------------------------------------------

  (defun ematch (g pat c vars b)
    "bindings (alists var -> class) under which PAT matches class C"
    (cond ((member pat vars)
           (let ((x (assoc pat b)))
             (cond ((null x) (list (acons pat (eg-find g c) b)))
                   ((= (eg-find g (cdr x)) (eg-find g c)) (list b))
                   (t nil))))
          ((integerp pat) (if (eql (eg-const g c) pat) (list b) nil))
          ((or (atom pat) (eq (car pat) :reg))
           (if (member (cons :leaf pat) (eg-class-nodes g c) :test #'equal) (list b) nil))
          (t
           (let ((out nil))
             (dolist (n (eg-class-nodes g c) out)
               (when (and (eq (car n) (car pat)) (= (length n) (length pat)))
                 (let ((bs (list b)))
                   (loop for p in (cdr pat) for a in (cdr n)
                         while bs
                         do (setq bs (mapcan (lambda (bb) (ematch g p a vars bb)) bs)))
                   (setq out (append bs out)))))))))

  (defun instantiate (rhs b)
    "RHS with each variable as its class"
    (cond ((assoc rhs b) (list :class (cdr (assoc rhs b))))
          ((atom rhs) rhs)
          ((eq (car rhs) 'quote) rhs)
          (t (cons (car rhs) (mapcar (lambda (x) (instantiate x b)) (cdr rhs))))))

  (defun rebuild (g)
    "close the classes under congruence"
    (loop
      (let ((memo (make-hash-table :test 'equal)) (merged nil))
        (dolist (c (eg-classes g))
          (dolist (n (eg-class-nodes g c))
            (let* ((cn (eg-canon g n)) (other (gethash cn memo)))
              (if (and other (/= (eg-find g other) (eg-find g c)))
                  (progn (eg-union g other c) (setq merged t))
                  (setf (gethash cn memo) (eg-find g c))))))
        (setf (eg-memo g) memo)
        (dolist (c (eg-classes g))
          (setf (gethash c (eg-nodes g))
                (remove-duplicates (mapcar (lambda (n) (eg-canon g n)) (gethash c (eg-nodes g))) :test #'equal)))
        (unless merged (return g)))))

  (defun rewrite-axioms ()
    "the DEFREWRITE identities of tile.lisp, as axioms (left to right)"
    (mapcar (lambda (r) (list (first r) (second r) (third r) (fourth r) nil)) *rewrites*))

  (defvar *eg-matches* 300 "matches of one axiom applied per round (ucas egraph.c's EG_MATCHES)")

  (defun eg-saturate (g &key (rounds 5) (limit 1500) (axioms (append *axioms* (rewrite-axioms))))
    "apply AXIOMS to every match until nothing changes, ROUNDS pass or the
     graph has LIMIT nodes; -> the number of rounds run"
    (dotimes (round rounds rounds)
      (let ((todo nil) (classes (eg-classes g)))
        (dolist (ax axioms)
          (destructuring-bind (name vars lhs rhs when) ax
            (declare (ignore name))
            (let ((n 0))
              (dolist (c classes)
                (when (< n *eg-matches*)
                  (dolist (b (ematch g lhs c vars nil))
                    (when (or (null when)
                              (apply when (mapcar (lambda (v) (let ((x (assoc v b))) (and x (eg-const g (cdr x))))) vars)))
                      (incf n)
                      (push (cons c (instantiate rhs b)) todo))))))))
        (dolist (c classes)
          ;; (wrap w c) is c when c fits w bits
          (dolist (n (eg-class-nodes g c))
            (when (and (string= (symbol-name (car n)) "WRAP") (eg-const g (second n)))
              (let ((w (gethash (eg-find g (third n)) (eg-uw g))))
                (when (and w (<= w (eg-const g (second n))))
                  (push (cons c (list :class (third n))) todo)))))
          ;; a constant class has its integer leaf
          (let ((k (eg-const g c)))
            (when (and k (not (member (cons :leaf k) (eg-class-nodes g c) :test #'equal)))
              (push (cons c k) todo))))
        (let ((changed nil))
          (dolist (td (nreverse todo))
            (when (< (eg-count g) limit)
              (when (eg-union g (car td) (eg-add g (cdr td))) (setq changed t))))
          (rebuild g)
          (unless changed (return (1+ round)))))))

  ;; ---- extraction --------------------------------------------------------------------

  (defun eg-best-terms (g)
    "hash: class -> (size . term), the smallest term of each class"
    (let ((best (make-hash-table)) (changed t))
      (loop while changed
            do (setq changed nil)
               (dolist (c (eg-classes g))
                 (dolist (n (eg-class-nodes g c))
                   (let ((s (if (eq (car n) :leaf)
                                (cons 1 (cdr n))
                                (let ((kids (mapcar (lambda (a) (gethash (eg-find g a) best)) (cdr n))))
                                  (and (every #'identity kids)
                                       (cons (1+ (reduce #'+ (mapcar #'car kids)))
                                             (cons (car n) (mapcar #'cdr kids))))))))
                     (when (and s (let ((old (gethash c best))) (or (null old) (< (car s) (car old)))))
                       (setf (gethash c best) s changed t))))))
      best))

  (defun eg-best-term (g c &optional (best (eg-best-terms g)))
    (cdr (gethash (eg-find g c) best)))

  (defun eg-stats (g) (list (length (eg-classes g)) (eg-count g))))

;;; ---- the core algebra ------------------------------------------------------------
;;; Ring and lattice laws of the core primitives; WRAP and SEXT absorption.
;;; Commutativity is written for two operands: guest n-ary sums are split
;;; first (+-split).

(defaxiom +-comm (a b) (+ a b) (+ b a))
(defaxiom *-comm (a b) (* a b) (* b a))
(defaxiom and-comm (a b) (logand a b) (logand b a))
(defaxiom or-comm (a b) (logior a b) (logior b a))
(defaxiom xor-comm (a b) (logxor a b) (logxor b a))
(defaxiom +-split (a b c) (+ a b c) (+ (+ a b) c) :both t)
(defaxiom +-assoc (a b c) (+ (+ a b) c) (+ a (+ b c)) :both t)
(defaxiom and-assoc (a b c) (logand (logand a b) c) (logand a (logand b c)) :both t)
(defaxiom or-assoc (a b c) (logior (logior a b) c) (logior a (logior b c)) :both t)
(defaxiom sub-is-add-neg (a b) (- a b) (+ a (- b)) :both t)
(defaxiom not-is-neg-minus-1 (a) (lognot a) (- (- a) 1))
(defaxiom neg-neg (a) (- (- a)) a)
(defaxiom de-morgan-and (a b) (lognot (logand a b)) (logior (lognot a) (lognot b)) :both t)
(defaxiom de-morgan-or (a b) (lognot (logior a b)) (logand (lognot a) (lognot b)) :both t)
(defaxiom not-not (a) (lognot (lognot a)) a)
(defaxiom and-or-distrib (a b m) (logand (logior a b) m) (logior (logand a m) (logand b m)) :both t)
(defaxiom shl-is-mul (x k) (ash x k) (* x (ash 1 k)) :when (and k (<= 0 k 63)))
(defaxiom shl-shl (x a b) (ash (ash x a) b) (ash x (+ a b)) :when (and a b (>= a 0) (>= b 0)))
;; under (wrap w ...), a wider wrap of an operand changes nothing
(defaxiom wrap-wrap (w v x) (wrap w (wrap v x)) (wrap w x) :when (and w v (<= w v)))
(defaxiom wrap-narrow (w v x) (wrap w (wrap v x)) (wrap v x) :when (and w v (< v w)))
(defaxiom wrap-+-l (w v a b) (wrap w (+ (wrap v a) b)) (wrap w (+ a b)) :when (and w v (<= w v)))
(defaxiom wrap---l (w v a b) (wrap w (- (wrap v a) b)) (wrap w (- a b)) :when (and w v (<= w v)))
(defaxiom wrap---r (w v a b) (wrap w (- a (wrap v b))) (wrap w (- a b)) :when (and w v (<= w v)))
(defaxiom wrap-*-l (w v a b) (wrap w (* (wrap v a) b)) (wrap w (* a b)) :when (and w v (<= w v)))
(defaxiom wrap-and-l (w v a b) (wrap w (logand (wrap v a) b)) (wrap w (logand a b)) :when (and w v (<= w v)))
(defaxiom wrap-or-l (w v a b) (wrap w (logior (wrap v a) b)) (wrap w (logior a b)) :when (and w v (<= w v)))
(defaxiom wrap-xor-l (w v a b) (wrap w (logxor (wrap v a) b)) (wrap w (logxor a b)) :when (and w v (<= w v)))
(defaxiom wrap-not (w v a) (wrap w (lognot (wrap v a))) (wrap w (lognot a)) :when (and w v (<= w v)))
(defaxiom wrap-neg (w v a) (wrap w (- (wrap v a))) (wrap w (- a)) :when (and w v (<= w v)))
(defaxiom wrap-sext (w v a) (wrap w (sext v a)) (wrap w a) :when (and w v (<= w v)))
(defaxiom wrap-shl (w v x k) (wrap w (ash (wrap v x) k)) (wrap w (ash x k)) :when (and w v k (>= k 0) (<= w (+ v k))))
(defaxiom sext-wrap (n m x) (sext n (wrap m x)) (sext n x) :when (and n m (<= n m)))
(defaxiom sext-sext (n m x) (sext n (sext m x)) (sext n x) :when (and n m (<= n m)))
;; a wrap distributes over the logic operations
(defaxiom wrap-and (w a b) (wrap w (logand a b)) (logand (wrap w a) (wrap w b)) :both t)
(defaxiom wrap-or (w a b) (wrap w (logior a b)) (logior (wrap w a) (wrap w b)) :both t)
