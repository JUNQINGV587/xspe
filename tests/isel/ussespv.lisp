;;;; ussespv.lisp - USSE programs -> SPIR-V: the plans, and every covering against the USSE semantics (isel_ussespv).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each covering's SSA plan is evaluated step by step with the SPIR-V
;;;; semantics (src/isa/spirv, under *USSESPV-FENV*) and compared with the
;;;; USSE operation's lane body, on special and pseudo-random floats (and
;;;; words for the integer ones). A plan of a transcendental function (GLSL
;;;; Log2, Exp2, InverseSqrt) agrees within Vulkan's allowance, the pair's
;;;; policy (docs/shade.md): here 2^-20 relative.

(in-package :isel)

(defvar *seed* 7)
(defun rnd (bits)
  (let ((r 0))
    (loop for i below (ceiling bits 31)
          do (setq *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648)
                   r (logior (ash r 31) *seed*)))
    (ldb (byte bits 0) r)))

(defparameter *specials*
  (list #x00000000 #x80000000 #x3F800000 #xBF800000 #x7F800000 #xFF800000 #x7FC00000 #x00000001 #x80400000
        #x3F000000 #x40490FDB #xC2C80000 #x4B000001 #x3EAAAAAB))

(defun sample (k kind)
  (cond ((eq kind :u32) (if (< k 6) (nth k '(0 1 #xFFFFFFFF #x80000000 31 32)) (rnd 32)))
        ((< k (length *specials*)) (nth k *specials*))
        (t (logior (ash (rnd 1) 31) (ash (+ 110 (rnd 4)) 23) (rnd 23)))))

(defun nan-p (a) (and (= (ldb (byte 8 23) a) 255) (/= (ldb (byte 23 0) a) 0)))
(defun close-p (a b inexact)
  (or (= a b) (and (nan-p a) (nan-p b))
      (and inexact (not (nan-p a)) (not (nan-p b))
           (let ((x (bits-f32 a)) (y (bits-f32 b)))
             (and (< (abs x) 1e30) (<= (abs (- x y)) (* (expt 2.0 -20) (max (abs x) (abs y)))))))))

;; the static leaves (the decoded types) as variables, and a value for each: a type of the operand model
(defparameter *leaf-vars*
  (loop for leaf in *usse-static-leaves* for k from 0 collect (cons leaf (intern (format nil "TYPE~D" k) :isel))))

(print-ussespv-plans)

;; each covering on samples: the lane variables, and for one with static choices the word's fields and the
;; decoded types at random (a choice with no plan, or a path that writes nothing, skipped)
(let ((plans 0) (checked 0) (skipped 0) (failed nil))
  (dolist (p (ussespv-plans))
    (when (third p)
      (incf plans)
      (let* ((insn (find-insn 'isa.usse::usse (first p))) (kind (second p))
             (plan (sixth p)) (static (mentions-p plan '(:static)))
             (inexact (labels ((g (x) (and (consp x) (or (and (eq (car x) :op) (consp (second x))) (some #'g x))))) (g plan))))
        (multiple-value-bind (params body) (usse-lane-map-static insn)
          (let ((body (sublis *leaf-vars* body :test #'equal)) (plan (sublis *leaf-vars* plan :test #'equal)))
            (dotimes (s (if static 600 60))
              (let* ((vals (loop for i below (length params)
                                 collect (sample (if (< s 14) (mod (+ s (* 5 i)) 14) (+ 14 s))
                                                 (if (and static (oddp (floor s 2))) (if (eq kind :f32) :u32 :f32) kind))))
                     (word (if static
                               (append (mapcar (lambda (f) (list (first f) (rnd (third f)))) (insn-fields insn))
                                       (mapcar (lambda (l) (list (cdr l) (mod (rnd 4) 9))) *leaf-vars*)
                                       (list (list 'isa.usse::cpu nil)))
                               nil))
                     (bindings (append (mapcar #'list params vals) word))
                     (got (ussespv-plan-value plan bindings)))
                (if (eq got :none)
                    (incf skipped)
                    (let ((want (eval `(let ,bindings (declare (ignorable ,@(mapcar #'first bindings))) ,body))))
                      (incf checked)
                      (unless (close-p (ldb (byte 32 0) want) (ldb (byte 32 0) got) inexact)
                        (pushnew (list (first p) bindings want got) failed :key #'first)))))))))))
  (format t "coverings: ~D, ~D samples, each against the USSE semantics (~D outside a plan)~@[; differ: ~S~]~%"
          plans checked skipped failed)
  (when failed (error "FAILED")))
