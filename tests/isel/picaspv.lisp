;;;; picaspv.lisp - PICA200 programs -> SPIR-V: the plans, and every covering against the PICA's semantics (isel_picaspv).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Each covering's SSA plan is evaluated step by step with the SPIR-V
;;;; semantics (src/isa/spirv, under *PICASPV-FENV*) and compared with the
;;;; PICA operation's lane body, on special and pseudo-random floats (the
;;;; samples of tests/isel/ussespv.lisp). A plan of a transcendental function
;;;; (GLSL Log2, Exp2, InverseSqrt) agrees within Vulkan's allowance, the pair's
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

(defun plan-value (ssa sources values kind)
  (let ((env nil) (ty (if (eq kind :f32) 'isa.spirv::f32 'isa.spirv::u32)))
    (labels ((arg (a) (cond ((integerp a) a) ((assoc a env) (cdr (assoc a env)))
                            (t (nth (position a (mapcar #'car sources)) values)))))
      (if (eq (car (first ssa)) :leaf)
          (arg (second (first ssa)))
          (progn
            (dolist (step ssa)
              (destructuring-bind (var op &rest args) step
                (let* ((cmp (and (stringp op) (or (search "Equal" op) (search "Less" op) (search "Greater" op))))
                       (logical (and (stringp op) (eql 0 (search "OpLogical" op))))
                       (sel (equal op "OpSelect"))
                       (fn (eval `(function ,(if logical
                                                 (isa.spirv:spv-sem-lambda op 'isa.spirv::bool)
                                                 (isa.spirv:spv-sem-lambda
                                                  op (if cmp 'isa.spirv::bool ty)
                                                  :ops (cond (cmp (list ty ty)) (sel (list 'isa.spirv::bool ty ty))
                                                             (t (make-list (length args) :initial-element ty)))
                                                  :fenv *picaspv-fenv*))))))
                  (push (cons var (apply fn (mapcar #'arg args))) env))))
            (cdr (first env)))))))

(print-picaspv-plans)

(let ((plans 0) (checked 0) (failed nil))
  (dolist (p (picaspv-plans))
    (when (third p)
      (incf plans)
      (let* ((insn (find-insn 'isa.pica::pica (first p))) (kind (second p))
             (inexact (some (lambda (s) (consp (second s))) (fourth p))))
        (multiple-value-bind (params body) (picaspv-lane-map insn)
          (dotimes (s 60)
            (let* ((vals (loop for i below (length params)
                               collect (sample (if (< s 14) (mod (+ s (* 5 i)) 14) (+ 14 s)) kind)))
                   (want (eval `(let ,(mapcar #'list params vals) (declare (ignorable ,@params)) ,body)))
                   (got (plan-value (fourth p) (fifth p) vals kind)))
              (incf checked)
              (unless (close-p (ldb (byte 32 0) want) (ldb (byte 32 0) got) inexact)
                (pushnew (list (first p) vals want got) failed :key #'first))))))))
  (format t "coverings: ~D, ~D samples, each against the PICA semantics~@[; differ: ~S~]~%" plans checked failed)
  (when failed (error "FAILED")))
