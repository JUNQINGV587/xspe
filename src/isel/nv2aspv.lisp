;;;; nv2aspv.lisp - NV2A vertex programs -> SPIR-V: each MAC and ILU operation covered by SPIR-V operations, as emitters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair front-end of the Xbox's vertex program (src/isa/nv2a/vp.lisp,
;;;; the ISAs NV2A-VPM and NV2A-VPI) as a guest and SPIR-V (src/isa/spirv) as
;;;; a host, over the generic matcher, as rsxspv.lisp is for the RSX's
;;;; vertex program (the NV2A's successor) and picaspv.lisp for the PICA200.
;;;; At build time, for each operation whose semantics is a result staged
;;;; from a lane map of its sources,
;;;;   (nvp-mac (fmap (a c) (fadd :f32 :rne a c) (nvp-src a) (nvp-src c)))
;;;; the lane body (the lane functions it calls, the NV2A's multiply
;;;; NVP-MUL-LANE and the -0 compare NVP-LT-LANE, inlined) is covered by the
;;;; SPIR-V host layer's float tiles (spv.lisp) under *NV2ASPV-FENV*, priced by
;;;; the GPU cost model; the cheapest cover becomes a branch of the generated
;;;; emitter NV2ASPV-PLAN. Its leaves are the sources (NVP-SRC, NVP-SRCX: an
;;;; operand swizzled and negated, the translator's to read) and constants.
;;;;
;;;; The pair's policy is rsxspv's (docs/shade.md): Vulkan's precision is
;;;; accepted for division and the transcendental functions; an undefined
;;;; host result never matches. What no tile covers (the dot products, DST,
;;;; ARL, EXP, LOG, LIT, and the operations whose lane body tests a float's
;;;; bits, as the NV2A's multiply does) is the run-time translator's or
;;;; refused: *NV2ASPV-UNCOVERED* names those operations, and
;;;; PRINT-NV2ASPV-PLANS lists them. The run-time translator (operands, the
;;;; staged writes, the stage interface) is not written yet: the plans are
;;;; what this pair gives.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(nv2aspv-plans print-nv2aspv-plans *nv2aspv-fenv* nv2aspv-lane-map))

  (dolist (m '("NVP-SRC" "NVP-SRCX" "NVP-MAC" "NVP-ILU"))
    (pushnew m *vocabulary-macros* :test #'string=))

  (defparameter *nv2aspv-fenv* '(:denorm :preserve :nan :preserve)
    "the float environment the translated modules are matched under")

  (defparameter *nv2aspv-isas* '(isa.nv2a::nv2a-vpm isa.nv2a::nv2a-vpi))

  (defun nv2aspv-fmap (form)
    "FMAP forms as the VMAP they are"
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((eq (car form) 'fmap) (nv2aspv-fmap (macroexpand-1 form)))
          (t (mapcar #'nv2aspv-fmap form))))

  (defun nv2aspv-inline (x)
    "X with the lane functions (DEFLANE) it calls inlined"
    (cond ((atom x) x)
          ((eq (car x) 'quote) x)
          ((assoc (car x) *shade-lanes*)
           (destructuring-bind (params body) (rest (assoc (car x) *shade-lanes*))
             (nv2aspv-inline (sublis (mapcar #'cons params (mapcar #'nv2aspv-inline (rest x))) body))))
          (t (mapcar #'nv2aspv-inline x))))

  (defun nv2aspv-source-p (x)
    (and (consp x) (symbolp (car x)) (member (symbol-name (car x)) '("NVP-SRC" "NVP-SRCX") :test #'string=)))

  (defun nv2aspv-lane-map (insn)
    "-> lane params, the lane body, the source forms of INSN's staged result, or nil when it is not a lane map
     of sources"
    (let ((v (lane-write (insn-body insn) '("NVP-MAC" "NVP-ILU"))))
      (and v (consp v) (string= (symbol-name (car v)) "FMAP")
           (lane-map (canon (nv2aspv-inline (canon (nv2aspv-fmap v))))
                     (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))
                     :operand-p #'nv2aspv-source-p))))

  (defun nv2aspv-ssa (plan)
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

  (defvar *nv2aspv-plans* nil)
  (defvar *nv2aspv-uncovered* nil "the operations no tile covers: the run-time translator's, or refused")

  (defun nv2aspv-plans ()
    "for each MAC and ILU operation: (isa name cost ssa sources), cost nil when no tile set covers it"
    (or *nv2aspv-plans*
        (progn
          (setq *nv2aspv-uncovered* nil)
          (setq *nv2aspv-plans*
                (loop for isa in *nv2aspv-isas*
                      append (let* ((insns (remove-if (lambda (i) (member (insn-name i) '(isa.nv2a::mnop isa.nv2a::inop)))
                                                      (isa-insn-list isa)))
                                    (maps (remove-if-not #'nv2aspv-lane-map insns))
                                    (ts (lane-tilings maps #'nv2aspv-lane-map (spv-float-host *nv2aspv-fenv*) :f32)))
                               (mapcar (lambda (insn)
                                         (let ((x (assoc insn ts)))
                                           (if (and x (second x))
                                               (destructuring-bind (i cost plan params sources) x
                                                 (declare (ignore i))
                                                 (list isa (insn-name insn) cost
                                                       (if (eq (car plan) :leaf) (list (list :leaf (second plan)))
                                                           (nv2aspv-ssa plan))
                                                       (mapcar #'cons params sources)))
                                               (progn (push (insn-name insn) *nv2aspv-uncovered*)
                                                      (list isa (insn-name insn) nil nil nil)))))
                                       insns)))))))

  (defun print-nv2aspv-plans ()
    (let ((ps (nv2aspv-plans)) (*print-pretty* nil))
      (dolist (p ps)
        (when (third p)
          (format t "~(~A~) [~D]~{ ~S~}~%" (second p) (third p)
                  (sublis (mapcar (lambda (s) (cons (car s) (list* (intern (string-downcase (symbol-name (car (cdr s)))) :keyword)
                                                                  (cdr (cdr s)))))
                                  (fifth p))
                          (fourth p)))))
      (format t "nv2a: ~D operations, ~D covered by SPIR-V operations; by the translator or refused:~{ ~(~A~)~}~%"
              (length ps) (count-if #'third ps) (mapcar #'second (remove-if #'third ps))))))

;;; ---- the generated emitter -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun nv2aspv-leaf-form (x sources)
    "a plan leaf at run time: a source id (sa sb sc by the source's operand), a constant vector"
    (if (integerp x)
        `(isa.spirv::sps-const sh 1 ,x)
        (let ((src (cdr (assoc x sources))))
          (ecase (intern (symbol-name (second src)) :keyword) (:a 'sa) (:b 'sb) (:c 'sc)))))

  (defun nv2aspv-case-body (ssa sources)
    (if (eq (car (first ssa)) :leaf)
        (nv2aspv-leaf-form (second (first ssa)) sources)
        (labels ((arg (a) (if (and (symbolp a) (char= (char (symbol-name a) 0) #\%)) a (nv2aspv-leaf-form a sources))))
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

;; (NV2ASPV-PLAN sh mac index sa sb sc): the id of the v4f32 result of the MAC (MAC 1) or ILU (MAC 0)
;; operation INDEX (its decoder's number) on the source ids (each already swizzled and negated), 0 when it
;; has no plan; (NV2ASPV-COVERED-P mac index): 1 when it has one
(defmacro define-nv2aspv-emitters ()
  (let ((mac nil) (ilu nil) (cmac nil) (cilu nil))
    (dolist (p (nv2aspv-plans))
      (when (third p)
        (let ((index (insn-index (find-insn (first p) (second p))))
              (body (nv2aspv-case-body (fourth p) (fifth p))))
          (if (eq (first p) 'isa.nv2a::nv2a-vpm)
              (progn (push `(,index ,body) mac) (push `(,index 1) cmac))
              (progn (push `(,index ,body) ilu) (push `(,index 1) cilu))))))
    `(progn
       (defun nv2aspv-plan (sh mac index sa sb sc)
         "the matched SPIR-V of operation INDEX of the MAC (MAC 1) or ILU slot on the source ids -> the result id, 0 for none"
         (declare (type isa.spirv::spv-shader sh) (type (unsigned-byte 1) mac) (type s32 index) (type u32 sa sb sc)
                  (ignorable sh sa sb sc))
         (if (= mac 1)
             (case index ,@(reverse mac) (otherwise 0))
             (case index ,@(reverse ilu) (otherwise 0))))
       (defun nv2aspv-covered-p (mac index)
         (declare (type (unsigned-byte 1) mac) (type s32 index))
         (if (= mac 1)
             (case index ,@(reverse cmac) (otherwise 0))
             (case index ,@(reverse cilu) (otherwise 0)))))))

(define-nv2aspv-emitters)
