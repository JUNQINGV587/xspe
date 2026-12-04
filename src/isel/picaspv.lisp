;;;; picaspv.lisp - PICA200 shader programs -> SPIR-V: each PICA operation covered by SPIR-V operations, as emitters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair front-end of the 3DS's shader units (src/isa/pica) as a guest
;;;; and SPIR-V (src/isa/spirv) as a host, over the generic matcher, as
;;;; ussespv.lisp is for the PS Vita's USSE. A PICA value is a vec4 of f32
;;;; lanes (core's VEC4), and a lane-wise operation is an FMAP:
;;;;   (pica-write dest (fmap (a b) (fadd :f32 :rne a b) (pica-src 1 src1 addr) (pica-src 2 src2 0)))
;;;; At build time the lane body of every operation that writes such a map
;;;; is covered by the SPIR-V host layer's float tiles (spv.lisp) under
;;;; *PICASPV-FENV*, priced by the GPU cost model; the cheapest cover becomes
;;;; a branch of the generated emitter PICASPV-PLAN, which writes those
;;;; SPIR-V instructions for one decoded instruction at run time. Its leaves
;;;; are the sources (PICA-SRC, PICA-SRCX: an operand through its
;;;; descriptor's swizzle and negation, the run-time translator's to read)
;;;; and constants.
;;;;
;;;; The pair's policy is ussespv's (docs/shade.md): Vulkan's precision is
;;;; accepted for division and the transcendental functions; an undefined
;;;; host result never matches, so MIN and MAX (a compare and a select) and
;;;; the PICA's multiply (0 * inf = +0) are covered as their bodies say or
;;;; not at all. The multiply is a DEFLANE (PICA-MUL-LANE), inlined into the
;;;; lane map; its NaN tests (FUNORD) are covered through two declared
;;;; rewrites (tile.lisp: a value is unordered with itself exactly when it is
;;;; a NaN) by OpFUnordNotEqual and OpLogicalOr, so MUL, MAD and MADI are
;;;; OpFMul, three self-compares, an or and two selects (and OpFAdd).
;;;;
;;;; What no tile covers (the dot products, MOVA, CMP, the flow control, the
;;;; emitter) is the run-time translator's (picaspvt.lisp), or refused:
;;;; *PICASPV-UNCOVERED* names those operations.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(picaspv-plans print-picaspv-plans *picaspv-fenv* picaspv-lane-map))

  (dolist (m '("PICA-SRC" "PICA-SRCX" "PICA-WRITE"))
    (pushnew m *vocabulary-macros* :test #'string=))

  (defparameter *picaspv-fenv* '(:denorm :preserve :nan :preserve)
    "the float environment the translated modules are matched under")

  (defun picaspv-fmap (form)
    "FMAP forms as the VMAP they are"
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((eq (car form) 'fmap) (picaspv-fmap (macroexpand-1 form)))
          (t (mapcar #'picaspv-fmap form))))

  (defun picaspv-inline-lanes (x)
    "X with the lane functions (DEFLANE) it calls inlined: the PICA's multiply (PICA-MUL-LANE) is one"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((assoc (car x) *shade-lanes*)
           (destructuring-bind (params body) (rest (assoc (car x) *shade-lanes*))
             (picaspv-inline-lanes (sublis (mapcar #'cons params (mapcar #'picaspv-inline-lanes (rest x))) body))))
          (t (mapcar #'picaspv-inline-lanes x))))

  (defun picaspv-leaf-p (x)
    (and (consp x) (member (symbol-name (car x)) '("PICA-SRC" "PICA-SRCX") :test #'string=)))

  (defun picaspv-write (body)
    "the (PICA-WRITE dest v) form of a body, wherever it is in BODY, or nil"
    (cond ((atom body) nil)
          ((and (symbolp (car body)) (string= (symbol-name (car body)) "PICA-WRITE")) body)
          (t (some #'picaspv-write body))))

  (defun picaspv-kind (insn)
    "the lane kind of INSN's result: :f32 when it writes a lane map, else nil"
    (let ((w (picaspv-write (insn-body insn))))
      (and w (consp (third w)) (string= (symbol-name (car (third w))) "FMAP") :f32)))

  (defun picaspv-lane-map (insn)
    "-> lane params, the lane body, the source forms, or nil (LANE-MAP of its write's value)"
    (let ((w (picaspv-write (insn-body insn))))
      (when (and w (picaspv-kind insn))
        (lane-map (canon (picaspv-inline-lanes (canon (picaspv-fmap (third w))))) (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))
                  :operand-p #'picaspv-leaf-p))))

  (defun picaspv-ssa (plan)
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

  (defvar *picaspv-plans* nil)
  (defvar *picaspv-uncovered* nil "the operations no tile covers: the run-time translator's, or refused")

  (defun picaspv-plans ()
    "for each PICA operation: (name kind cost ssa sources) with the SSA plan over lane leaves, or cost nil"
    (or *picaspv-plans*
        (let* ((insns (isa-insn-list 'isa.pica::pica))
               (fl (remove-if-not (lambda (i) (eq (picaspv-kind i) :f32)) insns))
               (ts (lane-tilings fl #'picaspv-lane-map (spv-float-host *picaspv-fenv*) :f32)))
          (setq *picaspv-uncovered* nil
                *picaspv-plans*
                (mapcar (lambda (insn)
                          (let ((x (assoc insn ts)))
                            (if (and x (second x))
                                (destructuring-bind (i cost plan params sources) x
                                  (declare (ignore i))
                                  (list (insn-name insn) (picaspv-kind insn) cost
                                        (if (eq (car plan) :leaf) (list (list :leaf (second plan))) (picaspv-ssa plan))
                                        (mapcar #'cons params sources)))
                                (progn (push (insn-name insn) *picaspv-uncovered*)
                                       (list (insn-name insn) (picaspv-kind insn) nil nil nil)))))
                        insns)))))

  (defun print-picaspv-plans ()
    (let ((ps (picaspv-plans)) (*print-pretty* nil))
      (dolist (p ps)
        (when (third p)
          (format t "~(~A~) ~(~A~) [~D]~{ ~S~}~%" (first p) (second p) (third p)
                  (sublis (mapcar (lambda (s) (cons (car s) (list* (intern (string-downcase (symbol-name (car (cdr s)))) :keyword)
                                                                  (cadr (cdr s)) nil)))
                                  (fifth p))
                          (fourth p)))))
      (format t "pica: ~D operations, ~D covered by SPIR-V operations; by the translator or refused:~{ ~(~A~)~}~%"
              (length ps) (count-if #'third ps) (mapcar #'first (remove-if #'third ps))))))

;;; ---- the generated emitter -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun picaspv-leaf-form (x sources)
    "a plan leaf at run time: a source id (s0 s1 s2 by the source's slot), a constant vector"
    (if (integerp x)
        `(isa.spirv::sps-const sh 1 ,x)
        (let* ((src (cdr (assoc x sources))) (k (second src)))
          (nth (- k 1) '(s0 s1 s2)))))

  (defun picaspv-case-body (ssa sources)
    (if (eq (car (first ssa)) :leaf)
        (picaspv-leaf-form (second (first ssa)) sources)
        (labels ((arg (a) (if (and (symbolp a) (char= (char (symbol-name a) 0) #\%)) a (picaspv-leaf-form a sources))))
          `(let* (,@(mapcar (lambda (step)
                              (list (first step)
                                    (spv-emit-step (list* (first step) (second step) (mapcar #'arg (cddr step)))
                                                   (lambda (op)
                                                     (if (and (stringp op) (or (search "Equal" op) (search "Less" op)
                                                                               (search "Greater" op) (eql 0 (search "OpLogical" op))))
                                                         '(isa.spirv::sps-t-v4bool sh)
                                                         '(isa.spirv::sps-t-v4f32 sh))))))
                            ssa))
             ,(first (car (last ssa))))))))

;; (PICASPV-PLAN sh index s0 s1 s2): the id of the v4f32 result of PICA instruction INDEX (its decoder's
;; number) on the source ids (s0 s1 s2: sources 1 2 3, each already swizzled and negated), 0 when it has no
;; plan; (PICASPV-COVERED-P index): 1 when it has one
(defmacro define-picaspv-emitters ()
  (let ((cases nil) (covered nil))
    (dolist (p (picaspv-plans))
      (let ((index (insn-index (find-insn 'isa.pica::pica (first p)))))
        (when (third p)
          (push `(,index ,(picaspv-case-body (fourth p) (fifth p))) cases)
          (push `(,index 1) covered))))
    `(progn
       (defun picaspv-plan (sh index s0 s1 s2)
         "the matched SPIR-V of PICA instruction INDEX on the source ids -> the result id, 0 for none"
         (declare (type isa.spirv::spv-shader sh) (type s32 index) (type u32 s0 s1 s2) (ignorable sh s0 s1 s2))
         (case index ,@(reverse cases) (otherwise 0)))
       (defun picaspv-covered-p (index)
         (declare (type s32 index))
         (case index ,@(reverse covered) (otherwise 0))))))

(define-picaspv-emitters)
