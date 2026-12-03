;;;; ussespv.lisp - USSE programs -> SPIR-V: each USSE operation covered by SPIR-V operations, as emitters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair front-end of the PS Vita's USSE (src/isa/usse) as a guest and
;;;; SPIR-V (src/isa/spirv) as a host, over the generic matcher, as
;;;; rsxspv.lisp is for the RSX's programs. Both sides are written in the
;;;; core vocabulary: a USSE value is a vec4 of 32-bit lanes (core's VEC4),
;;;; and a lane-wise operation is a VMAP (FMAP) on both sides.
;;;;
;;;; At build time, for every USSE operation whose semantics writes a lane
;;;; map of its sources,
;;;;   (usse-vec-write (fmap (a b) (fmul :f32 :rne a b) (usse-src 2) (usse-src 3)))
;;;; the lane body is covered by the SPIR-V host layer's tiles (spv.lisp):
;;;; the float tiles under *USSESPV-FENV* for a float destination
;;;; (USSE-VEC-WRITE), the integer tiles for an integer one
;;;; (USSE-INT-WRITE), priced by the GPU cost model. The cheapest cover
;;;; becomes a branch of a generated emitter (USSESPV-PLAN): C, after ctil,
;;;; that writes those SPIR-V instructions for one decoded instruction at
;;;; run time. Its leaves are the sources (USSE-SRC, USSE-SRCC, VBW-SRC),
;;;; which the run-time translator (ussespvt.lisp) reads as the operand
;;;; model says, and constants.
;;;;
;;;; The pair's policy is rsxspv's (docs/shade.md): Vulkan's precision is
;;;; accepted for the USSE's (division, the transcendental functions), an
;;;; undefined host result never matches (FMin on a NaN: MIN and MAX are a
;;;; compare and a select). The USSE's own rules are written around the
;;;; IEEE primitives in src/isa/usse.
;;;;
;;;; What no tile covers (dot products, derivatives, the moves, packs,
;;;; tests, colour operations, memory, textures, control) is written in
;;;; ussespvt.lisp, each with its reason, and *USSESPV-UNCOVERED* names it.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(ussespv-plans print-ussespv-plans *ussespv-fenv*))

  (dolist (m '("USSE-SRC" "USSE-SRCC" "USSE-SRCN" "VBW-SRC" "USSE-VEC-WRITE" "USSE-INT-WRITE" "USSE-ANY-WRITE"))
    (pushnew m *vocabulary-macros* :test #'string=))

  (defparameter *ussespv-fenv* '(:denorm :preserve :nan :preserve)
    "the float environment the translated modules are matched under")

  (defun ussespv-fmap (form)
    "FMAP forms as the VMAP they are"
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((eq (car form) 'fmap) (ussespv-fmap (macroexpand-1 form)))
          (t (mapcar #'ussespv-fmap form))))

  (defun ussespv-leaf-p (x)
    (and (consp x) (member (symbol-name (car x)) '("USSE-SRC" "USSE-SRCC" "USSE-SRCN" "VBW-SRC") :test #'string=)))

  (defun ussespv-write (body)
    "the write form of a body, (USSE-VEC-WRITE v) or (USSE-INT-WRITE v), wherever it is in BODY, or nil"
    (cond ((atom body) nil)
          ((and (symbolp (car body))
                (member (symbol-name (car body)) '("USSE-VEC-WRITE" "USSE-INT-WRITE" "USSE-ANY-WRITE") :test #'string=))
           body)
          (t (some #'ussespv-write body))))

  (defun ussespv-kind (insn)
    "the lane kind of INSN's result: :f32, :u32, :any (a move: the destination's type), or nil when it writes
     no lane map"
    (let ((w (ussespv-write (insn-body insn))))
      (and w (let ((n (symbol-name (car w))))
               (cond ((string= n "USSE-VEC-WRITE") :f32) ((string= n "USSE-ANY-WRITE") :any) (t :u32))))))

  (defun ussespv-lane-map (insn)
    "-> lane params, the lane body, the source forms, or nil (LANE-MAP of its write)"
    (let ((w (ussespv-write (insn-body insn))))
      (when w
        (lane-map (canon (ussespv-fmap (second w))) (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))
                  :operand-p #'ussespv-leaf-p))))

  (defun ussespv-int-host ()
    "the host table of the integer tiles (uvec4, compares, selects)"
    (list :tiles #'spv-int-tiles
          :leaf-p (lambda (expr kind leaves) (and (eq kind :u32) (or (member expr leaves) (integerp expr))))
          :cost #'spv-tile-cost :operand #'spv-operand-value :emitter #'spv-emit-step))

  (defun ussespv-ssa (plan)
    "PLAN as SSA, a step that appears again its first variable"
    (let ((out nil) (n 0) (seen nil))
      (labels ((emit (p)
                 (cond ((eq (car p) :leaf) (second p))
                       ((cdr (assoc p seen :test #'equal)))
                       (t (let ((args (mapcar #'emit (cddddr p))) (v (intern (format nil "%~D" (incf n)) :isel)))
                            (push (list* v (second p) args) out)
                            (push (cons p v) seen)
                            v)))))
        (emit plan)
        (nreverse out))))

  (defvar *ussespv-plans* nil)
  (defvar *ussespv-uncovered* nil "the operations no tile covers, written by hand or refused (ussespvt.lisp)")

  (defun ussespv-plans ()
    "for each USSE operation: (name kind cost ssa sources) with the SSA plan over lane leaves, or cost nil"
    (or *ussespv-plans*
        (let* ((insns (isa-insn-list 'isa.usse::usse))
               (fl (remove-if-not (lambda (i) (eq (ussespv-kind i) :f32)) insns))
               (in (remove-if-not (lambda (i) (member (ussespv-kind i) '(:u32 :any))) insns))
               (ts (append (lane-tilings fl #'ussespv-lane-map (spv-float-host *ussespv-fenv*) :f32)
                           (lane-tilings in #'ussespv-lane-map (ussespv-int-host) :u32))))
          (setq *ussespv-uncovered* nil
                *ussespv-plans*
                (mapcar (lambda (insn)
                          (let ((x (assoc insn ts)))
                            (if (and x (second x))
                                (destructuring-bind (i cost plan params sources) x
                                  (declare (ignore i))
                                  (list (insn-name insn) (ussespv-kind insn) cost
                                        (if (eq (car plan) :leaf) (list (list :leaf (second plan))) (ussespv-ssa plan))
                                        (mapcar #'cons params sources)))
                                (progn (push (insn-name insn) *ussespv-uncovered*)
                                       (list (insn-name insn) (ussespv-kind insn) nil nil nil)))))
                        insns)))))

  (defun print-ussespv-plans ()
    (let ((ps (ussespv-plans)) (*print-pretty* nil))
      (dolist (p ps)
        (when (third p)
          (format t "~(~A~) ~(~A~) [~D]~{ ~S~}~%" (first p) (second p) (third p)
                  (sublis (mapcar (lambda (s) (cons (car s) (list* (intern (string-downcase (symbol-name (car (cdr s)))) :keyword)
                                                                  (cddr s))))
                                  (fifth p))
                          (fourth p)))))
      (format t "usse: ~D operations, ~D covered by SPIR-V operations; by hand or refused:~{ ~(~A~)~}~%"
              (length ps) (count-if #'third ps) (mapcar #'first (remove-if #'third ps))))))

;;; ---- the generated emitter -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ussespv-leaf-form (x sources kind)
    "a plan leaf at run time: a source id (s0 s1 s2 by the source's slot), a constant vector"
    (if (integerp x)
        (if (eq kind :f32) `(isa.spirv::sps-const sh 1 ,x) `(isa.spirv::sps-iconst4 sh ,x))
        (let* ((src (cdr (assoc x sources))) (k (second src)))
          (if (string= (symbol-name (car src)) "VBW-SRC") 's2 (nth (- k 1) '(s0 s1 s2))))))

  (defun ussespv-case-body (ssa sources kind)
    (if (eq (car (first ssa)) :leaf)
        (ussespv-leaf-form (second (first ssa)) sources kind)
        (labels ((arg (a) (if (and (symbolp a) (char= (char (symbol-name a) 0) #\%)) a (ussespv-leaf-form a sources kind))))
          `(let* (,@(mapcar (lambda (step)
                              (list (first step)
                                    (spv-emit-step (list* (first step) (second step) (mapcar #'arg (cddr step)))
                                                   (lambda (op)
                                                     (cond ((and (stringp op) (or (search "Equal" op) (search "Less" op) (search "Greater" op)
                                                                                  (eql 0 (search "OpLogical" op))))
                                                            '(isa.spirv::sps-t-v4bool sh))
                                                           ((eq kind :f32) '(isa.spirv::sps-t-v4f32 sh))
                                                           (t '(isa.spirv::sps-t-v4i32 sh)))))))
                            ssa))
             ,(first (car (last ssa))))))))

;; (USSESPV-PLAN sh index s0 s1 s2): the id of the result of instruction INDEX (its decoder's number) on the
;; source ids (s0 s1 s2: the slots 1 2 3, v4f32 or v4i32 as the result's kind), 0 when it has no plan;
;; (USSESPV-KIND-OF index): 1 a float result, 2 an integer one, 3 a move (the destination's type), 0 none
(defmacro define-ussespv-emitters ()
  (let ((cases nil) (kinds nil))
    (dolist (p (ussespv-plans))
      (let ((index (insn-index (find-insn 'isa.usse::usse (first p)))))
        (when (third p)
          (push `(,index ,(ussespv-case-body (fourth p) (fifth p) (second p))) cases)
          (push `(,index ,(case (second p) (:f32 1) (:u32 2) (t 3))) kinds))))
    `(progn
       (defun ussespv-plan (sh index s0 s1 s2)
         "the matched SPIR-V of USSE instruction INDEX on the source ids -> the result id, 0 for none"
         (declare (type isa.spirv::spv-shader sh) (type s32 index) (type u32 s0 s1 s2) (ignorable sh s0 s1 s2))
         (case index ,@(reverse cases) (otherwise 0)))
       (defun ussespv-kind-of (index)
         (declare (type s32 index))
         (case index ,@(reverse kinds) (otherwise 0))))))

(define-ussespv-emitters)
