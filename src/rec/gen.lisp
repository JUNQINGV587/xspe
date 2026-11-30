;;;; gen.lisp - emitters made from isel plans, at build time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Nobody writes a guest -> x86-64 translation here. The isel (a pair's
;;;; front-end, src/isel/<guest>x86.lisp) finds, for each guest
;;;; instruction it can cover, variants: each the cheapest plans of x86-64
;;;; forms for what the instruction writes (a GPR, a state slot, guest
;;;; memory), checked against the guest semantics, and the field tests
;;;; (guards) under which they hold. GEN-EMITTER turns the variants into a
;;;; run-time function (a guest's pair glue, src/rec/<guest>x86.lisp,
;;;; defines one per instruction)
;;;;
;;;;   (rec-native/NAME insn emit) -> t, or nil when a guard fails
;;;;
;;;; which, with EMIT, writes the plan's forms for the decoded instruction
;;;; (emit.lisp places the guest registers), and without it counts the guest
;;;; registers the instruction would use (to choose the hot ones). A plan is
;;;; a tree: (:op form kind operand-kinds child...) or (:leaf x); its children
;;;; are the form's operands in the order of the tile's parameters, and the
;;;; form's operand list says which encoding role (reg, rm, vvvv, imm) each
;;;; one has. The generated code is post-order:
;;;;
;;;;   leaf, register      (rec-gpr-in ra)          its alias, or loaded
;;;;   leaf, 64-bit const  (rec-const-in value)     MOV r64, imm64
;;;;   leaf, immediate     the value, as the form's imm
;;;;   leaf, state slot    (rec-state-in off width) loaded from the state
;;;;   form                (rec-dest want rwin o1 o2), then x86-emit
;;;;                       (255: no register)
;;;;   static choice       (if test ...): decided when the instruction is
;;;;                       translated (its fields, its address PC)
;;;;
;;;; Every write's plan runs first (stores last: a load sees memory as the
;;;; instruction found it), then each root register becomes its target
;;;; (rec-gpr-out, rec-state-out), so no write clobbers what another reads.
;;;; A write whose plan is, under a static test, the target's own value is
;;;; left out then (mtspr writes one SPR of several).
;;;; An instruction with no plan, or whose guards fail, is not native: the
;;;; translator calls the interpreter for it (rec-emit-fallback).

(in-package :rec)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defun tile-of (op)
    (or (find op (isel::x86-tiles) :key (lambda (x) (getf x :op)) :test #'equal)
        (error "no x86 tile ~S" op)))

  (defun gen-plan (plan kind want)
    "-> the forms emitting PLAN (a value of KIND), the variable holding its
     result register (nil for an effect), and the variables to bind (name .
     type); WANT: the preferred result register (a form)"
    (let ((forms nil) (vars nil) (n 0))
      (labels ((new-var (type)
                 (let ((v (intern (format nil "V~D" (incf n)) :rec)))
                   (push (cons v type) vars)
                   v))
               (leaf (x kind)
                 (cond ((and (consp x) (eq (car x) :reg))
                        (let ((v (new-var 'u8)))
                          (push `(setq ,v (rec-gpr-in ,(second x))) forms)
                          v))
                       ((and (consp x) (eq (car x) :slot))
                        (let ((v (new-var 'u8)))
                          (push `(setq ,v (rec-state-in (rec-state-off ,(second x)) (rec-state-width ,(second x))))
                                forms)
                          v))
                       ((eq kind :i64)
                        (let ((v (new-var 'u8)))
                          (push `(setq ,v (rec-const-in (wrap 64 ,x))) forms)
                          v))
                       (t
                        (let ((v (new-var 'u64)))
                          (push `(setq ,v (wrap 64 ,x)) forms)
                          v))))
               (branch (p kind want)
                 "-> the forms of P (nil: none, a guard excludes it) and its result"
                 (let ((saved forms))
                   (setq forms nil)
                   (let* ((r (and p (node p kind want))) (mine (nreverse forms)))
                     (setq forms saved)
                     (values mine r))))
               (node (p kind want)
                 (cond
                   ((eq (car p) :leaf) (leaf (second p) kind))
                   ((eq (car p) :static)
                    (let ((r (and (not (eq kind :effect)) (new-var 'u8))))
                      (multiple-value-bind (fa ra) (branch (third p) kind want)
                        (multiple-value-bind (fb rb) (branch (fourth p) kind want)
                          (push `(if ,(second p)
                                     (progn ,@fa ,@(and r ra `((setq ,r ,ra))))
                                     (progn ,@fb ,@(and r rb `((setq ,r ,rb)))))
                                forms)))
                      r))
                   (t
                    (destructuring-bind (op rkind okinds &rest children) (cdr p)
                      (declare (ignore rkind))
                      (let* ((tile (tile-of op))
                             (name (if (consp op) (second op) op))
                             (params (getf tile :params))
                             (args (loop for c in children for k in okinds
                                         collect (node c k 255)))
                             (form (if (x86-form-host-p name)
                                       (find-x86-form name)
                                       ;; isel selects none of these (hostcpu.lisp)
                                       (error "~S: the build CPU cannot run ~S" op name)))
                             (ops (x86f-operands form))
                             (mem (getf tile :mem))
                             (addr (and mem (nth (position 'isel::addr params) args)))
                             (dest (find-if (lambda (o) (member (fifth o) '(:w :rw))) ops))
                             (store (and mem (eq mem (first dest))))
                             (regargs (loop for a in args for k in okinds for pn in params
                                            when (and (eq k :i64) (not (eq pn (first dest))))
                                              collect a))
                             (rwin (let ((i (position (first dest) params)))
                                     (if i (nth i args) 255)))
                             (r (if store nil (new-var 'u8))))
                        (when (> (length regargs) 2)
                          (error "~S: more than two register inputs" op))
                        (unless store
                          (push `(setq ,r (rec-dest ,want ,rwin ,(or (first regargs) 255)
                                                    ,(or (second regargs) 255)))
                                forms))
                        (flet ((role (role)
                                 (let ((o (find role ops :key #'second)))
                                   (cond ((null o) 0)
                                         ((eq o dest) (or r 0))
                                         (t (let ((i (position (first o) params)))
                                              (if i (nth i args) 0)))))))
                          (push (if mem
                                    ;; the r/m is the memory operand [membase + addr]
                                    `(rec-x86-mem (x86-form-index ,name) ,(role :reg) ,addr
                                                  ,(role :vvvv) ,(role :imm))
                                    `(rec-x86 (x86-form-index ,name) ,(role :reg) ,(role :rm)
                                              ,(role :vvvv) ,(role :imm)))
                                forms))
                        r))))))
        (let ((root (node plan kind want)))
          (values (nreverse forms) root (nreverse vars))))))

  (defun plan-gprs (plan)
    "the register fields a plan reads"
    (cond ((null plan) nil)
          ((eq (car plan) :leaf)
           (let ((x (second plan))) (and (consp x) (eq (car x) :reg) (list (second x)))))
          (t (remove-duplicates (mapcan #'plan-gprs (isel::plan-children plan))))))

  (defun plan-size (plan)
    "the most scratch registers PLAN may take: one per form and leaf"
    (cond ((null plan) 0)
          ((eq (car plan) :leaf) 1)
          ((eq (car plan) :static) (max (plan-size (third plan)) (plan-size (fourth plan))))
          (t (+ 1 (reduce #'+ (mapcar #'plan-size (cddddr plan)))))))

  (defun target-leaf (target)
    "the leaf that reads TARGET's own value"
    (case (car target)
      (:gpr (list :reg (second target)))
      (:slot (list :slot (second target)))
      (t nil)))

  (defun plan-same (plan target)
    "a static test under which PLAN's value is TARGET's own (t: always), or nil"
    (cond ((null plan) nil)
          ((and (eq (car plan) :leaf) (target-leaf target) (equal (second plan) (target-leaf target))) t)
          ((eq (car plan) :static)
           (let ((a (plan-same (third plan) target)) (b (plan-same (fourth plan) target)) (c (second plan)))
             (cond ((and (eq a t) (eq b t)) t)
                   ((and (null a) (null b)) nil)
                   ((null a) (if (eq b t) `(not ,c) `(and (not ,c) ,b)))
                   ((null b) (if (eq a t) c `(and ,c ,a)))
                   (t `(if ,c ,a ,b)))))
          (t nil)))

  (defun gen-variant (writes)
    "-> the forms that emit the variant's WRITES ((target . plan) ...), the
     forms that count its registers, and its variables"
    (let* ((single (and (= (length writes) 1) (eq (car (car (first writes))) :gpr)))
           (order (append (remove :store writes :key #'caar) (remove-if-not (lambda (w) (eq (caar w) :store)) writes)))
           (emit nil) (commit nil) (vars nil))
      (dolist (w order)
        (let* ((target (car w)) (plan (cdr w)) (effect (eq (car target) :store))
               (same (and (not effect) (plan-same plan target))))
          (unless (eq same t)
            (multiple-value-bind (forms root vs)
                (gen-plan plan (if effect :effect :i64)
                          (if single `(rec-gpr-want ,(second target)) 255))
              ;; one plan's variables apart from another's
              (let ((alist (mapcar (lambda (v) (cons (car v) (gensym (symbol-name (car v))))) vs)))
                (setq forms (sublis alist forms) root (sublis alist root)
                      vars (append vars (mapcar (lambda (v) (cons (cdr (assoc (car v) alist)) (cdr v))) vs))))
              (let ((out (case (car target)
                           (:gpr `((rec-gpr-out ,(second target) ,root)))
                           (:slot `((rec-state-out (rec-state-off ,(second target)) ,(third target) ,root)))
                           (t nil))))
                (push (if same `(unless ,same ,@forms) `(progn ,@forms)) emit)
                (when out (push (if same `(unless ,same ,@out) `(progn ,@out)) commit)))))))
      (let ((gprs (remove-duplicates
                   (append (loop for w in writes when (eq (caar w) :gpr) collect (second (car w)))
                           (mapcan (lambda (w) (plan-gprs (cdr w))) writes)))))
        (values (append (nreverse emit) (nreverse commit))
                `((rec-need-temps ,(reduce #'+ (mapcar (lambda (w) (plan-size (cdr w))) writes)))
                  ,@(mapcar (lambda (g) `(rec-count ,g)) gprs))
                vars))))

  (defun variant-fits-p (variant)
    "do the variant's plans fit in the scratch registers?"
    (<= (reduce #'+ (mapcar (lambda (w) (plan-size (cdr w))) (third variant))) +rec-nscratch+))

  (defun gen-emitter (fn insn variants)
    "(FN insn emit) for INSN's VARIANTS ((cost guards writes assume) ...):
     the first whose guards hold emits (EMIT) or counts its registers -> t;
     none -> nil"
    (let ((fields (insn-fields insn)))
      `(defun ,fn (insn emit)
         (declare (type u32 insn) (ignorable insn))
         (let ((isel::pc *rec-insn-pc*)
               ,@(mapcar (lambda (f) `(,(first f) (ldb (byte ,(third f) ,(second f)) insn))) fields))
           (declare (type u64 isel::pc) (ignorable isel::pc ,@(mapcar #'first fields)))
           (cond
             ,@(loop for v in variants
                     when (variant-fits-p v)
                       collect (multiple-value-bind (emit count vars) (gen-variant (third v))
                                 `((and ,@(second v))
                                   (if emit
                                       (let ,(mapcar (lambda (v) `(,(car v) 0)) vars)
                                         (declare ,@(mapcar (lambda (v) `(type ,(cdr v) ,(car v))) vars)
                                                  (ignorable ,@(mapcar #'car vars)))
                                         (rec-begin-insn)
                                         ,@emit)
                                       (progn ,@count))
                                   t)))
             (t nil)))))))
