;;;; plan.lisp - the presenter's operations planned onto Voodoo instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; As VK-OP-PLAN does for Vulkan (src/isa/vk/cost.lisp): the instructions whose DEFVD body
;;;; calls a gfx operation (gfx-draw, gfx-clear, gfx-flip) make it; the cheapest is the plan.
;;;; Texture upload has no gfx op: its instruction is the texture window's write (VD-TEX-WRITE),
;;;; planned here by name. What no instruction makes is refused, with the reason:
;;;;
;;;;   (vd-op-plan 'draw :kind 1)   ; -> (:op draw :refused "...") indexed draws: the Voodoo
;;;;                                ;    takes one triangle's vertices at a time
;;;;   (vd-op-plan 'clear :aspects 1) ; -> (:op clear :command fastfillCMD :cost 1 ...)
;;;;
;;;; The fixed parameters: a command's body that sets an op's parameter to a constant fixes it
;;;; (triangleCMD: draw kind direct, 3 vertices); VD-OP-PLAN takes a command only when every
;;;; value given is free or fixed to that value.

(in-package :isa.voodoo)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun vd-find-call (fn body)
    "the first call of FN in BODY (a tree), or nil"
    (cond ((atom body) nil)
          ((and (symbolp (car body)) (string= (symbol-name (car body)) (symbol-name fn))) body)
          (t (or (vd-find-call fn (car body)) (vd-find-call fn (cdr body))))))

  (defun vd-op-commands (op)
    "((command fixes) ...): the DEFVDs whose body calls GFX-<OP>, FIXES the parameters it
     passes as constants (:param value ...)"
    (let* ((gop (gfx-op op)) (out nil))
      (dolist (s *vd-sems* (nreverse out))
        (let ((call (vd-find-call (gop-fn gop) (vd-expand-helpers (third s)))))
          (when call
            (let ((fixes nil))
              (loop for (name) in (gop-params gop) for arg in (cddr call)
                    do (cond ((integerp arg) (setq fixes (list* (intern (symbol-name name) :keyword) arg fixes)))
                             ((and (consp arg) (eq (car arg) 'gfx-code))
                              (setq fixes (list* (intern (symbol-name name) :keyword)
                                                 (gfx-enum-code (second arg) (third arg)) fixes)))))
              (push (list (car s) fixes) out))))))))

(defun vd-op-plan (op &rest values)
  "the cheapest instruction that makes operation OP with VALUES (:param value ...) ->
   (:op op :command c :cost clocks :fixes (...)), or (:op op :refused why)"
  (when (string= (symbol-name op) "UPLOAD")
    (return-from vd-op-plan
      (list :op op :command 'vd-tex-write :cost (cost-units (cost-class-entry (vd-cost-model) :texel-download))
            :note "two 16-bit texels or four 8-bit ones a write ([SST1] 8)")))
  (let ((best nil))
    (dolist (m (vd-op-commands op))
      (when (loop for (k v) on values by #'cddr
                  always (let ((fixed (getf (second m) k :free))) (or (eq fixed :free) (eql fixed v))))
        (when (or (null best) (< (vd-cost (first m)) (vd-cost (first best))))
          (setq best m))))
    (if best
        (list :op op :command (first best) :cost (vd-cost (first best)) :fixes (second best))
        (list :op op :refused
              (format nil "no Voodoo instruction makes ~(~A~)~{ ~(~S~) ~S~}: ~A" op values
                      (if (vd-op-commands op) "every one fixes another value (e.g. triangleCMD: direct draws of 3 vertices)"
                          "the Voodoo has no such command"))))))

(defun vd-cost-model ()
  (if (string= (symbol-name (isa-model 'voodoo)) "SST1") 'voodoo-sst1 'voodoo-v2))
