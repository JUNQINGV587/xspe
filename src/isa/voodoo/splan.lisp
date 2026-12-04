;;;; splan.lisp - state changes planned by inverting the DEFVD meanings.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A guest's pair says what abstract state it wants (gfx fields and values); the planner
;;;; finds the register writes whose meaning (sem.lisp, DEFVD) gives it, as VK-STATE-CHANGE-
;;;; PLAN does for Vulkan's commands. Nothing maps a guest mode to a register value by hand:
;;;;
;;;;   1. the registers: the state DEFVDs whose writes (VD-WRITES) hold a wanted field
;;;;   2. each register's fields: those its DEFVD body reads, (vd-field REG F v) and
;;;;      (ldb (byte s p) v) forms, found in the body itself
;;;;   3. each wanted field's dependencies: the fields whose change changes it, found by running
;;;;      the DEFVD on a scratch Voodoo (VD-PROBE)
;;;;   4. the values: the dependencies not yet fixed, enumerated when they are 12 bits or fewer,
;;;;      else solved as an affine function of one field (probed at its middle and one above)
;;;;
;;;;   (vd-state-plan vd '(((depth test) 1) ((scissor 0 x) 16)))
;;;;     -> (("fbzMode" . #x10) ("clipLeftRight" . #x100000)) and the fields refused, each with
;;;;        its reason
;;;;
;;;; The register values start from VD's (unwanted fields keep theirs). This runs where a pair
;;;; plans (the evaluator); its answers for a guest's states are what a lowered pair would bake.

(in-package :isa.voodoo)

(defun vd-gfx-get (gfx place)
  "the value of PLACE (group [i] field) in GFX"
  (let* ((group (first place)) (field (car (last place))) (i (and (= (length place) 3) (second place)))
         (acc (gfx-sym 'gfx group field)) (x (funcall acc gfx)))
    (if i (aref x i) x)))

(defun vd-body-fields (register)
  "((lo . width) ...): the bits of REGISTER's value its DEFVD reads"
  (let ((out nil) (sem (vd-sem register)))
    (labels ((walk (x)
               (when (consp x)
                 (cond ((and (eq (car x) 'vd-field) (eq (fourth x) 'v))
                        (let ((f (vd-find-field (second x) (third x))))
                          (pushnew (cons (second f) (third f)) out :test #'equal)))
                       ((and (eq (car x) 'ldb) (eq (third x) 'v) (consp (second x)))
                        ;; a width or position may be a model constant (+vd-clip-bits+)
                        (flet ((n (y) (if (symbolp y) (symbol-value y) y)))
                          (pushnew (cons (n (third (second x))) (n (second (second x)))) out :test #'equal))))
                 (mapc #'walk x))))
      (walk (vd-expand-helpers (third sem))))
    (nreverse out)))

(defvar *vd-scratch* nil)

(defun vd-probe (vd register v)
  "the abstract state after REGISTER is written with V on a copy of VD's registers"
  (unless *vd-scratch* (setq *vd-scratch* (make-vd)))
  (let ((s *vd-scratch*))
    (replace (vd-reg s) (vd-reg vd)) (replace (vd-treg s) (vd-treg vd))
    (setf (vd-gfx s) (make-gfx))
    (funcall (vd-sem-fn register) s v 0)
    (vd-gfx s)))

(defun vd-current (vd register)
  (let ((i (vd-reg-index* register)))
    (if (search "TREX" (string-upcase (fifth (vd-find-register (vd-build-table) register))))
        (aref (vd-treg vd) i) (aref (vd-reg vd) i))))

(defun vd-reg-index* (register) (ash (second (vd-find-register (vd-build-table) register)) -2))

(defun vd-changes-at (vd register f v place)
  "does flipping field F (its low bit, or all its bits) of V change PLACE?"
  (let ((m (ash (- (ash 1 (cdr f)) 1) (car f)))
        (base (vd-gfx-get (vd-probe vd register v) place)))
    (or (not (eql base (vd-gfx-get (vd-probe vd register (logxor v (ash 1 (car f)))) place)))
        (not (eql base (vd-gfx-get (vd-probe vd register (logxor v m)) place))))))

(defun vd-deps (vd register fields v place)
  "the fields PLACE depends on: those whose change changes it at V, and at V with one of those
   flipped (a field that matters only when another is set: fbzMode's stipple pattern)"
  (let ((deps (remove-if-not (lambda (f) (vd-changes-at vd register f v place)) fields)))
    (dolist (d (copy-list deps) deps)
      (let ((v2 (logxor v (ash (- (ash 1 (cdr d)) 1) (car d)))))
        (dolist (f fields)
          (when (and (not (member f deps :test #'equal)) (vd-changes-at vd register f v2 place))
            (setq deps (append deps (list f)))))))))

(defun vd-solve-register (vd register wants)
  "REGISTER's value giving WANTS ((place value) ...), from its current value -> (values v refused)"
  (let ((v (vd-current vd register)) (fixed nil) (refused nil) (fields (vd-body-fields register)))
    (dolist (w wants)
      (let* ((place (first w)) (target (second w))
             (base (vd-gfx-get (vd-probe vd register v) place))
             (deps (vd-deps vd register fields v place))
             (free (remove-if (lambda (f) (member f fixed :test #'equal)) deps))
             (bits (reduce #'+ (mapcar #'cdr free)))
             (found nil))
        (cond
          ((eql base target) (setq found t))
          ((and free (<= bits 12))
           (dotimes (k (ash 1 bits))
             (unless found
               (let ((x v) (rest k))
                 (dolist (f free)
                   (setq x (dpb (ldb (byte (cdr f) 0) rest) (byte (cdr f) (car f)) x)
                         rest (ash rest (- (cdr f)))))
                 (when (eql (vd-gfx-get (vd-probe vd register x) place) target)
                   (setq v x found t))))))
          ((= (length free) 1)
           ;; probed at the field's middle, P and P + 1, away from a clamp at 0
           (let* ((f (first free)) (bs (byte (cdr f) (car f))) (p (ash 1 (- (cdr f) 1)))
                  (g0 (vd-gfx-get (vd-probe vd register (dpb p bs v)) place))
                  (g1 (vd-gfx-get (vd-probe vd register (dpb (+ p 1) bs v)) place))
                  (a (and (integerp g0) (integerp g1) (- g1 g0))))
             (when (and (integerp target) a (/= a 0) (= (mod (- target g0) a) 0))
               (let ((x (+ p (/ (- target g0) a))))
                 (when (and (>= x 0) (< x (ash 1 (cdr f)))
                            (eql (vd-gfx-get (vd-probe vd register (dpb x bs v)) place) target))
                   (setq v (dpb x bs v) found t)))))))
        (if found
            (setq fixed (append free fixed))
            (push (list place target (format nil "no value of ~A gives it (fields ~S)" register deps)) refused))))
    (values v (nreverse refused))))

(defun vd-state-plan (vd wants)
  "the register writes giving WANTS ((place value) ...) -> (values ((register . value) ...) refused)"
  (let ((by-reg nil) (refused nil))
    (dolist (w wants)
      (let ((reg (find-if (lambda (c) (and (eq (second (vd-sem c)) :state)
                                           (member (list (first (first w)) (car (last (first w)))) (vd-writes c)
                                                   :test (lambda (a b) (and (string= (symbol-name (first a)) (symbol-name (first b)))
                                                                            (string= (symbol-name (second a)) (symbol-name (second b))))))))
                          (vd-commands))))
        (if reg
            (let ((e (assoc reg by-reg))) (if e (nconc e (list w)) (push (list reg w) by-reg)))
            (push (list (first w) (second w) "no Voodoo register writes it") refused))))
    (let ((writes nil))
      (dolist (e (reverse by-reg))
        (multiple-value-bind (v r) (vd-solve-register vd (string (car e)) (cdr e))
          (push (cons (string (car e)) v) writes)
          (setq refused (append refused r))))
      (values (nreverse writes) refused))))
