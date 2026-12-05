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
;;;;   3. each wanted field's dependencies and values: core's GFX-SOLVE-WORD (src/core/gfx.lisp),
;;;;      the generic inversion every described GPU host shares, probing the DEFVD on a scratch
;;;;      Voodoo (VD-PROBE)
;;;;
;;;;   (vd-state-plan vd '(((depth test) 1) ((scissor 0 x) 16)))
;;;;     -> (("fbzMode" . #x10) ("clipLeftRight" . #x100000)) and the fields refused, each with
;;;;        its reason
;;;;
;;;; The register values start from VD's (unwanted fields keep theirs). This runs where a pair
;;;; plans (the evaluator); its answers for a guest's states are what a lowered pair would bake.

(in-package :isa.voodoo)

(defun vd-gfx-get (gfx place)
  "the value of PLACE (group [i] field) in GFX (core's GFX-PLACE-GET)"
  (gfx-place-get gfx place))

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

(defun vd-solve-register (vd register wants)
  "REGISTER's value giving WANTS ((place value) ...), from its current value -> (values v refused):
   core's GFX-SOLVE-WORD over the fields its DEFVD body reads, probing the DEFVD"
  (gfx-solve-word (lambda (x) (vd-probe vd register x)) (vd-current vd register) (vd-body-fields register) wants
                  :name register))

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
