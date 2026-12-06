;;;; plan.lisp - SceGxm calls planned by inverting the commands' meanings (DEFGXM, then GXM-DERIVE).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; With the SGX as the GPU host, a presenter says what abstract state it wants (gfx places and
;;;; values); the planner finds the SceGxm calls whose meaning gives it, as the Voodoo's planner
;;;; (src/isa/voodoo/splan.lisp) does for register writes. Nothing maps a mode to an argument by
;;;; hand: a call's meaning is its DEFGXM body (cmd.lisp) followed by GXM-DERIVE (derive.lisp).
;;;;
;;;;   1. a parameter's variables, from its domain: an enumeration one variable of its values, a
;;;;      (field pos width) one of k << pos, each field of a (fields ...) one, u32 and f32 a number
;;;;   2. the variables a wanted place depends on: those whose change changes it, found by running
;;;;      the command on the state and deriving (GXM-PROBE; the state put back after), also with one
;;;;      other variable changed
;;;;   3. the values: the free variables enumerated when they have at most 4096 combinations, and
;;;;      in each at most one number solved as an affine function (probed at two points, checked)
;;;;   4. a parameter that only indexes an array (an attribute's, a stream's) is tried at each value
;;;;
;;;;   (gxm-state-plan g '(((raster cull-mode) 2) ((depth compare) 3)))
;;;;     -> ((set-cull-mode 2) (set-front-depth-func #x...)) and the places refused, each with its
;;;;        reason; G is then the state after those calls
;;;;
;;;; The other arguments of a call keep their current values (GXM-<NAME>-NOW). A gfx operation is
;;;; made by the command whose body calls it (GXM-OP-PLAN), as VD-OP-PLAN does; that command's own
;;;; arguments (a draw's topology, index type, count) are solved the same way. The maintainer chose
;;;; this: the planner solves them, the presenter does not pass them.

(in-package :isa.gxm)

(defun gxm-gfx-get (gfx place)
  "the value of PLACE (group [i] field) in GFX"
  (let* ((group (first place)) (field (car (last place))) (i (and (= (length place) 3) (second place)))
         (x (funcall (gfx-sym 'gfx group field) gfx)))
    (if i (aref x i) x)))

(defun gxm-op-command-p (cmd)
  "does CMD's body make a gfx operation (a draw)?"
  (labels ((walk (x) (and (consp x) (or (find (car x) *gfx-ops* :key #'gop-fn) (some #'walk x)))))
    (walk (gxc-body cmd))))

(defun gxm-probe (g cmd args place)
  "PLACE of the abstract state after CMD with ARGS on G; G as it was after"
  (let ((saved (apply (gxc-save cmd) g args)))
    (apply (gxc-fn cmd) g args)
    (gxm-derive g)
    (prog1 (gxm-gfx-get (sgx-gfx g) place)
      (apply (gxc-put cmd) g saved args))))

(defun gxm-domain-values (d)
  "the values of the finite domain D, or nil"
  (cond ((and (consp d) (eq (car d) 'enum)) (cdr d))
        ((and (consp d) (eq (car d) 'field))
         (loop for k below (ash 1 (third d)) collect (ash k (second d))))))

(defun gxm-vars (cmd)
  "CMD's variables: (i :set values), (i :sub pos width) or (i :num type), I the parameter's position"
  (loop for p in (gxc-params cmd) for i from 0
        unless (member (first p) (gxc-index cmd))
          append (let ((d (second p)))
                   (cond ((gxm-domain-values d) (list (list i :set (gxm-domain-values d))))
                         ((and (consp d) (eq (car d) 'fields))
                          (mapcar (lambda (f) (list i :sub (first f) (second f))) (cdr d)))
                         (t (list (list i :num d)))))))

(defun gxm-var-values (v)
  (ecase (second v)
    (:set (third v))
    (:sub (loop for k below (ash 1 (fourth v)) collect k))))

(defun gxm-var-set (args v x)
  "ARGS with variable V at X"
  (let ((a (copy-list args)) (i (first v)))
    (setf (nth i a) (if (eq (second v) :sub) (dpb x (byte (fourth v) (third v)) (nth i a)) x))
    a))

(defun gxm-var-get (args v)
  (if (eq (second v) :sub) (ldb (byte (fourth v) (third v)) (nth (first v) args)) (nth (first v) args)))

(defun gxm-var-others (v x)
  "two values of V other than X, to probe it with"
  (ecase (second v)
    (:set (let ((r (remove x (third v)))) (list (first r) (car (last r)))))
    (:sub (list (logxor x 1) (logxor x (- (ash 1 (fourth v)) 1))))
    (:num (if (eq (third v) 'f32) (list (+ x 1.0) (- x 0.5)) (list (logxor x 1) (logand (+ x #x1000) #xFFFFFFFF))))))

(defun gxm-deps-1 (g cmd args place)
  (let ((base (gxm-probe g cmd args place)))
    (remove-if-not (lambda (v)
                     (some (lambda (x) (and x (not (eql base (gxm-probe g cmd (gxm-var-set args v x) place)))))
                           (gxm-var-others v (gxm-var-get args v))))
                   (gxm-vars cmd))))

(defun gxm-deps (g cmd args place)
  "the variables of CMD that PLACE depends on at ARGS, and at ARGS with one variable changed (a
   variable that matters only with another set: blending on, and a blend function)"
  (let ((deps (gxm-deps-1 g cmd args place)))
    (dolist (v (gxm-vars cmd) deps)
      (dolist (x (gxm-var-others v (gxm-var-get args v)))
        (when x
          (let ((more (set-difference (gxm-deps-1 g cmd (gxm-var-set args v x) place) deps :test #'equal)))
            (when more
              (dolist (d (cons v more)) (pushnew d deps :test #'equal)))))))))

(defun gxm-var-range-p (v x)
  (if (eq (third v) 'f32) (floatp x) (and (integerp x) (<= 0 x #xFFFFFFFF))))

(defun gxm-solve-num (g cmd args v place target)
  "ARGS with the number V solved so that CMD gives TARGET, or nil: probed at P and P + 1, P from 0,
   the target itself and the middle of the range (away from a clamp), as an affine function"
  (let ((float (eq (third v) 'f32)))
    (dolist (p (if float (list 0.0 (float target 1.0)) (remove-duplicates (remove-if-not #'integerp (list 0 target #x8000))))
               nil)
      (when (gxm-var-range-p v p)
        (let ((y0 (gxm-probe g cmd (gxm-var-set args v p) place))
              (y1 (gxm-probe g cmd (gxm-var-set args v (+ p (if float 1.0 1))) place)))
          (when (and (numberp y0) (numberp y1) (/= y0 y1))
            (let* ((x (+ p (/ (- target y0) (- y1 y0))))
                   (x (if float (coerce x 'single-float) (and (integerp x) x)))
                   (a (and x (gxm-var-range-p v x) (gxm-var-set args v x))))
              (when (and a (eql (gxm-probe g cmd a place) target))
                (return a)))))))))

(defun gxm-solve (g cmd args place target &optional fixed also)
  "ARGS changed in PLACE's variables (not those of FIXED) so that CMD gives TARGET and keeps ALSO
   ((place value) ...) -> (values args variables), or nil: the finite variables enumerated (at most
   4096 combinations), at most one number solved in each"
  (let* ((deps (set-difference (gxm-deps g cmd args place) fixed :test #'equal))
         (finite (remove :num deps :key #'second))
         (nums (remove-if-not (lambda (v) (eq (second v) :num)) deps))
         (combos (reduce #'* (mapcar (lambda (v) (length (gxm-var-values v))) finite))))
    (when (and deps (<= (length nums) 1) (<= combos 4096) (or (null nums) (numberp target)))
      (dotimes (k combos nil)
        (let ((a args) (rest k))
          (dolist (v finite)
            (let ((vals (gxm-var-values v)))
              (setq a (gxm-var-set a v (nth (mod rest (length vals)) vals)) rest (floor rest (length vals)))))
          (let ((a (if nums (gxm-solve-num g cmd a (first nums) place target) a)))
            (when (and a (eql (gxm-probe g cmd a place) target)
                       (every (lambda (w) (eql (gxm-probe g cmd a (first w)) (second w))) also))
              (return (values a deps)))))))))

(defun gxm-index-args (g cmd)
  "for each value of CMD's index parameters: the arguments, each other parameter at its current value"
  (let* ((params (gxc-params cmd))
         (combos (list (mapcar (lambda (p) (or (first (gxm-domain-values (second p))) (if (eq (second p) 'f32) 0.0 0)))
                               params))))
    (dolist (ix (gxc-index cmd))
      (let ((i (position ix params :key #'first)))
        (setq combos (loop for c in combos
                           append (mapcar (lambda (x) (let ((a (copy-list c))) (setf (nth i a) x) a))
                                          (gxm-domain-values (second (nth i params))))))))
    (mapcar (lambda (c) (apply (gxc-now cmd) g c)) combos)))

(defun gxm-state-plan (g wants)
  "the SceGxm calls giving WANTS ((place value) ...) from G -> (values ((command arg...) ...) refused);
   G becomes the state after the calls. A call that gives several wants is made once: its variables
   that an earlier want chose stay as chosen, else any change that keeps the earlier wants."
  (let ((calls nil) (fixed nil) (refused nil))   ; FIXED: ((command arg...) variables want...)
    (dolist (w wants)
      (destructuring-bind (place target) w
        (gxm-derive g)
        (unless (eql (gxm-gfx-get (sgx-gfx g) place) target)
          (let ((found nil))
            (dolist (cmd *gxm-cmds*)
              (unless (or found (gxm-op-command-p cmd))
                (dolist (args (gxm-index-args g cmd))
                  (unless found
                    (let* ((same (find-if (lambda (c) (and (eq (car c) (gxc-name cmd))
                                                           (every (lambda (ix) (let ((i (position ix (gxc-params cmd) :key #'first)))
                                                                                 (eql (nth i (cdr c)) (nth i args))))
                                                                  (gxc-index cmd))))
                                          calls))
                           (held (and same (cadr (assoc same fixed))))
                           (before (and same (cddr (assoc same fixed)))))
                      ;; the variables earlier wants chose held; else any, those wants kept
                      (multiple-value-bind (a vars) (multiple-value-bind (a vars) (gxm-solve g cmd args place target held)
                                                      (if a (values a vars) (and same (gxm-solve g cmd args place target nil before))))
                        (when a
                          (apply (gxc-fn cmd) g a)
                          (let ((call (cons (gxc-name cmd) a)))
                            (if same
                                (progn (setf (cdr same) a)
                                       (setf (cdr (assoc same fixed)) (cons (union held vars :test #'equal)
                                                                            (cons w before))))
                                (progn (push call calls) (push (list* call vars (list w)) fixed)))
                            (setq found call)))))))))
            (unless found
              (push (list place target "no SceGxm state call gives it (a draw gives its own: GXM-OP-PLAN)") refused))))))
    ;; a later call may undo an earlier want
    (gxm-derive g)
    (dolist (w wants)
      (unless (or (eql (gxm-gfx-get (sgx-gfx g) (first w)) (second w)) (find (first w) refused :key #'first :test #'equal))
        (push (list (first w) (second w) "a later call changed it") refused)))
    (values (nreverse calls) (nreverse refused))))

(defun gxm-op-plan (op &optional g wants)
  "the command that makes the gfx operation OP (its body calls it) -> (values command args refused):
   with G, its arguments solved so that the call gives WANTS ((place value) ...), the draw's own
   (the topology, the index type, the count...), each argument not wanted at its current value; G
   becomes the state after the call. Without G: (values command call-form)"
  (let* ((fn (gfx-sym 'gfx op))
         (cmd (find-if (lambda (c)
                         (labels ((walk (x) (if (and (consp x) (eq (car x) fn)) x (and (consp x) (some #'walk x)))))
                           (walk (gxc-body c))))
                       *gxm-cmds*)))
    (cond
      ((null cmd) nil)
      ((null g)
       (labels ((walk (x) (if (and (consp x) (eq (car x) fn)) x (and (consp x) (some #'walk x)))))
         (values (gxc-name cmd) (walk (gxc-body cmd)))))
      (t
       (let ((args (first (gxm-index-args g cmd))) (held nil) (done nil) (refused nil))
         (dolist (w wants)
           (destructuring-bind (place target) w
             (unless (eql (gxm-probe g cmd args place) target)
               (multiple-value-bind (a vars)
                   (multiple-value-bind (a vars) (gxm-solve g cmd args place target held done)
                     (if a (values a vars) (gxm-solve g cmd args place target nil done)))
                 (if a
                     (setq args a held (union held vars :test #'equal))
                     (push (list place target (format nil "no argument of ~(~A~) gives it" (gxc-name cmd)))
                           refused))))
             (push w done)))
         (apply (gxc-fn cmd) g args)
         (values (gxc-name cmd) args (nreverse refused)))))))

;;; ---- calls planned when a presenter is built ------------------------------------------------------
;;;
;;;   (define-gxm-calls name (earlier ...) prep fixed vars [op op-fixed])
;;;
;;; defines (NAME var ...), the host calls (host.lisp) that give FIXED ((place value) ...) and VARS
;;; ((var place base second end [:op]) ...: a number at run time) on the state the EARLIER definitions'
;;; calls leave, then OP's command (a draw) with OP-FIXED and the vars marked :op, its own arguments. They are planned
;;; now: at the bases, at each var's second value (the others at their bases), and checked at the
;;; ends. An argument is the base's plus each var's change times its distance from its base; a call
;;; whose arguments are not affine in the vars, or whose command changes with them, stops the build,
;;; with the call named. PREP (a function of the planning state, or nil) sets what is a program's fact
;;; and no gfx place gives: an attribute's PA register, which the shader patcher reads from the GXP.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *gxm-planned* nil "((name prep calls) ...): the calls DEFINE-GXM-CALLS planned, at the bases")

  (defun gxm-plan-state (earlier prep)
    "a fresh state, PREP run on it and the EARLIER definitions' calls made"
    (let ((g (make-sgx)))
      (when prep (funcall prep g))
      (dolist (name earlier g)
        (let ((e (assoc name *gxm-planned*)))
          (unless e (error "DEFINE-GXM-CALLS: no earlier definition ~S" name))
          (dolist (c (third e)) (apply (gxc-fn (find-gxm-cmd (car c))) g (cdr c)))))))

  (defun gxm-plan-at (earlier prep fixed vars ks op op-fixed)
    "the calls for FIXED, VARS at the values KS, then OP's (with OP-FIXED and the vars marked :op)
     -> ((command arg...) ...)"
    (let* ((g (gxm-plan-state earlier prep))
           (state (append fixed (loop for v in vars for k in ks unless (eq (sixth v) :op) collect (list (second v) k))))
           (own (append op-fixed (loop for v in vars for k in ks when (eq (sixth v) :op) collect (list (second v) k)))))
      (multiple-value-bind (calls refused) (gxm-state-plan g state)
        (when refused (error "DEFINE-GXM-CALLS: the planner refuses ~S" refused))
        (if op
            (multiple-value-bind (cmd args refused) (gxm-op-plan op g own)
              (when (or refused (null cmd)) (error "DEFINE-GXM-CALLS: the planner refuses ~S for ~S" refused op))
              (append calls (list (cons cmd args))))
            calls))))

  (defun gxm-plan-bake (earlier prep fixed vars op op-fixed)
    "-> ((command (base-arg (delta ...)) ...) ...): each call's arguments, affine in VARS"
    (let* ((ks0 (mapcar #'third vars))
           (base (gxm-plan-at earlier prep fixed vars ks0 op op-fixed))
           (moved (loop for v in vars for i from 0
                        collect (let ((ks (copy-list ks0)))
                                  (setf (nth i ks) (fourth v))
                                  (gxm-plan-at earlier prep fixed vars ks op op-fixed)))))
      (dolist (m moved)
        (unless (equal (mapcar #'car m) (mapcar #'car base))
          (error "DEFINE-GXM-CALLS: the calls change with a var: ~S and ~S" (mapcar #'car base) (mapcar #'car m))))
      (let ((baked (loop for c in base for j from 0
                         collect (cons (car c)
                                       (loop for a in (cdr c) for k from 0
                                             collect (list a (loop for v in vars for m in moved
                                                                   collect (/ (- (nth k (cdr (nth j m))) a)
                                                                              (- (fourth v) (third v)))))))))
            (ends (gxm-plan-at earlier prep fixed vars (mapcar #'fifth vars) op op-fixed)))
        ;; checked at the ends
        (loop for c in baked for e in ends
              do (loop for (a ds) in (cdr c) for got in (cdr e)
                       do (let ((want (+ a (loop for v in vars for d in ds sum (* d (- (fifth v) (third v)))))))
                            (unless (and (car c) (= want got)
                                         (or (integerp a) (every #'zerop ds) (floatp got)))
                              (error "DEFINE-GXM-CALLS: ~(~A~) is not affine in ~S (~S planned, ~S baked)"
                                     (car c) (mapcar #'first vars) got want)))))
        (values baked base))))

  (defun gxm-baked-arg (a ds vars)
    "the run-time form of an argument: its base A and its changes DS by VARS"
    (let ((terms (loop for v in vars for d in ds
                       unless (zerop d)
                         collect (if (integerp d) `(* ,d (- ,(first v) ,(third v))) (error "a float change ~S" d)))))
      (cond ((null terms) a)
            ((floatp a) (error "DEFINE-GXM-CALLS: a float argument that changes"))
            (t `(wrap 32 (+ ,a ,@terms)))))))

(defmacro define-gxm-calls (name earlier prep fixed vars &optional op op-fixed)
  (let ((prep-fn (and prep (eval prep))))
    (multiple-value-bind (baked base) (gxm-plan-bake earlier prep-fn fixed vars op op-fixed)
      (setq *gxm-planned* (cons (list name prep-fn base) (remove name *gxm-planned* :key #'first)))
      `(progn
         (defun ,name ,(mapcar #'first vars)
           (declare (type s64 ,@(mapcar #'first vars)) (ignorable ,@(mapcar #'first vars)))
           ,@(mapcar (lambda (c) `(gxm-host-call (,(car c) ,@(mapcar (lambda (ad) (gxm-baked-arg (first ad) (second ad) vars))
                                                                       (cdr c)))))
                     baked)
           nil)))))
