;;;; symexec.lisp - what an instruction writes, as expressions over what it reads.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Method: symbolic execution [KING76]; see docs/refs.md.
;;;;
;;;; Matching needs "the new value of rt" as one expression over the inputs,
;;;; but semantics are written as programs: local variables (let, setq,
;;;; psetq), helper macros that write several places (a result register,
;;;; and flags depending on instruction fields), tests on fields. SYMEXEC
;;;; runs such a program symbolically:
;;;;
;;;;  - variables hold expressions; a let binds new cells, setq/psetq update
;;;;    them; (setf (:reg x) e) and other places are recorded as writes;
;;;;  - a test is folded when it is constant under the ISA's field
;;;;    assumptions (*ASSUME*: say, flag fields 0 and register fields nonzero
;;;;    and distinct);
;;;;    otherwise both branches run and a place or variable they leave
;;;;    different becomes :unknown (fine for flags the guest never reads);
;;;;  - CL macros (when, cond, case, and, or ...) are expanded as they come;
;;;;  - any other special operator (loops, block/return, flet ...) makes the
;;;;    whole program unsupported: every write and variable is :unknown.
;;;;
;;;; The result is the alist of writes and the final variable values.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defvar *assume* nil "alist: field -> value assumed when folding tests")

  (defun cell (env var) (cdr (assoc var env)))

  (defun free-symbols-p (x)
    "does X mention a variable (a symbol that is not T, NIL or a keyword, in
     an argument position)?"
    (cond ((null x) nil)
          ((symbolp x) (not (or (eq x t) (keywordp x))))
          ((atom x) nil)
          ((eq (car x) 'quote) nil)
          (t (some #'free-symbols-p (cdr x)))))

  (defun plain-calls-p (x)
    "is X built only of calls to ordinary functions, numbers and quoted data?"
    (cond ((atom x) t)
          ((eq (car x) 'quote) t)
          (t (and (symbolp (car x)) (not (keywordp (car x))) (fboundp (car x))
                  (not (macro-function (car x))) (not (special-operator-p (car x)))
                  (every #'plain-calls-p (cdr x))))))

  (defun fold-test (test)
    ":true, :false or :unknown, with the field assumptions substituted"
    (let ((x (sublis *assume* test)))
      (if (or (free-symbols-p x) (not (consp x)) (not (plain-calls-p x)))
          (cond ((null x) :false) ((eq x t) :true) ((integerp x) :true) (t :unknown))
          (if (eval x) :true :false))))

  (defun snapshot (env) (mapcar (lambda (b) (cons (car b) (car (cdr b)))) env))
  (defun restore (env snap) (loop for b in env for s in snap do (setf (car (cdr b)) (cdr s))))

  (defun sx-body (forms env w)
    (let ((v nil))
      (dolist (f forms) (multiple-value-setq (v w) (sx f env w)))
      (values v w)))

  (defun sx (form env w)
    "-> value expression and writes, symbolically executing FORM in ENV
     (alist var -> (expr)); the cells of ENV are updated"
    (cond
      ((symbolp form)
       (let ((c (cell env form))) (values (if c (car c) form) w)))
      ((atom form) (values form w))
      ((eq (car form) 'quote) (values form w))
      ((eq (car form) 'progn) (sx-body (cdr form) env w))
      ((member (car form) '(let let*))
       (let ((new env))
         (dolist (b (second form))
           (let ((var (if (consp b) (car b) b)) (init (if (consp b) (second b) nil)))
             (multiple-value-bind (v w2) (sx init (if (eq (car form) 'let*) new env) w)
               (setq w w2)
               (push (list var v) new))))
         (sx-body (remove-if #'declare-form-p (cddr form)) new w)))
      ((eq (car form) 'setq)
       (let ((v nil))
         (loop for (var e) on (cdr form) by #'cddr
               do (multiple-value-setq (v w) (sx e env w))
                  (let ((c (cell env var)))
                    (if c (setf (car c) v) (push (cons var v) w))))
         (values v w)))
      ((eq (car form) 'psetq)
       (let ((vals nil))
         (loop for (var e) on (cdr form) by #'cddr
               do (multiple-value-bind (v w2) (sx e env w) (setq w w2) (push (cons var v) vals)))
         (dolist (p (nreverse vals))
           (let ((c (cell env (car p))))
             (if c (setf (car c) (cdr p)) (push p w))))
         (values nil w)))
      ((eq (car form) 'setf)
       (let ((v nil))
         (loop for (place e) on (cdr form) by #'cddr
               do (multiple-value-setq (v w) (sx e env w))
                  (let ((where (if (and (consp place) (eq (car place) :reg))
                                   (list :reg (sx (second place) env w))
                                   (list :place (sx place env w)))))
                    (push (cons where v) w)))
         (values v w)))
      ((eq (car form) 'if)
       (multiple-value-bind (tv w1) (sx (second form) env w)
         (case (fold-test tv)
           (:true (sx (third form) env w1))
           (:false (sx (fourth form) env w1))
           (t
            (let ((snap (snapshot env)))
              (multiple-value-bind (a wa) (sx (third form) env w1)
                (let ((after-a (snapshot env)))
                  (restore env snap)
                  (multiple-value-bind (b wb) (sx (fourth form) env w1)
                    ;; variables: equal in both branches, or unknown
                    (loop for cell in env for x in after-a
                          unless (equal (car (cdr cell)) (cdr x))
                            do (setf (car (cdr cell)) :unknown))
                    (values (if (equal a b) a `(if ,tv ,a ,b))
                            (merge-writes wa wb w1))))))))))
      ((eq (car form) 'lambda)
       (values (list* 'lambda (second form)
                      (mapcar (lambda (x) (sublis (mapcar (lambda (b) (cons (car b) (car (cdr b))))
                                                          (remove-if (lambda (b) (member (car b) (second form))) env))
                                                  x))
                              (cddr form)))
               w))
      ((and (symbolp (car form)) (macro-function (car form))
            (eq (symbol-package (car form)) (find-package :cl)))
       (sx (macroexpand-1 form) env w))
      ;; loops, non-local exits, local functions ...: not modelled; the
      ;; whole program has no symbolic result (a CL macro may expand to these
      ;; in one implementation and to something else in another, so refusing
      ;; them is also what keeps results the same everywhere)
      ((and (symbolp (car form)) (special-operator-p (car form)))
       (throw 'unsupported :unsupported))
      (t
       (let ((args nil))
         (dolist (a (cdr form))
           (multiple-value-bind (v w2) (sx a env w) (setq w w2) (push v args)))
         (let ((call (cons (car form) (nreverse args))))
           ;; a call that may have an effect (a host function such as a
           ;; memory write, or any function that is neither CL's nor the core
           ;; vocabulary's) is recorded as a write, so it is never dropped
           (when (effectful-p (car form))
             (push (cons (list :effect (car form)) call) w))
           (values call w))))))

  (defparameter *effectful-vocabulary* '("MEM-WRITE")
    "core vocabulary forms that have an effect (guest memory writes)")

  (defun effectful-p (f)
    (and (symbolp f) (not (keywordp f))
         (or (member (symbol-name f) *effectful-vocabulary* :test #'string=) t)
         (or (member (symbol-name f) *effectful-vocabulary* :test #'string=)
             (let ((p (symbol-package f)))
               (not (and p (member (package-name p) '("COMMON-LISP" "CORE") :test #'string=)
                         (not (host-function-p f))))))))

  (defun host-function-p (f)
    (member f core::*ctil-hosts* :key #'car))

  (defun merge-writes (wa wb base)
    "the writes after two branches: a place written differently is :unknown"
    (let ((out base))
      (dolist (p (append wa wb))
        (unless (member p base :test #'eq)
          (let ((a (assoc (car p) wa :test #'equal)) (b (assoc (car p) wb :test #'equal)))
            (unless (assoc (car p) out :test #'equal)
              (push (cons (car p) (if (and a b (equal (cdr a) (cdr b))) (cdr a) :unknown)) out)))))
      out))

  (defun symexec (body &optional env)
    "-> the writes of BODY (alist place -> expression), latest first, and the
     final environment"
    (let* ((env (mapcar (lambda (b) (list (car b) (cdr b))) env))
           (w (catch 'unsupported
                (multiple-value-bind (v w) (sx-body body env nil)
                  (declare (ignore v))
                  (list w)))))
      (if (eq w :unsupported)
          (values (list (cons :unsupported :unknown))
                  (mapcar (lambda (b) (list (car b) :unknown)) env))
          (values (car w) env)))))
