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
;;;; map of its sources (read as one by guest-usse.lisp, which the USSE host
;;;; layer shares),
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
;;;; What no tile covers (dot products, derivatives, the conditional moves, packs,
;;;; tests, colour operations, memory, textures, control) is written in
;;;; ussespvt.lisp, each with its reason, and *USSESPV-UNCOVERED* names it.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(ussespv-plans print-ussespv-plans *ussespv-fenv* ussespv-word-tiles ussespv-plan-value))

  (defparameter *ussespv-fenv* '(:denorm :preserve :nan :preserve)
    "the float environment the translated modules are matched under")

  (defun ussespv-const-p (expr)
    "a constant leaf: an integer, or (one word translated) a static form, computed then"
    (or (integerp expr) (and *static-p* (consp expr) (static-p expr))))

  (defvar *ussespv-word-tiles* nil)

  (defun ussespv-word-tiles ()
    "the tiles of a lane of words: the integer tiles, the float tiles under *USSESPV-FENV* and the bitcasts
     between a float lane and its bits (a move's and a test's float comparisons read the word's bits as a
     float)"
    (or *ussespv-word-tiles*
        (setq *ussespv-word-tiles*
              (append (spv-int-tiles) (spv-float-tiles *ussespv-fenv*)
                      (list (list :op "OpBitcast" :rkind :u32 :params '(b) :okinds '(:f32) :body 'b)
                            (list :op "OpBitcast" :rkind :f32 :params '(b) :okinds '(:u32) :body 'b))))))

  (defun ussespv-int-host ()
    "the host table of a lane of words (an integer result, a move, a test's 0 or 1): USSESPV-WORD-TILES,
     the sources words"
    (list :tiles #'ussespv-word-tiles
          :leaf-p (lambda (expr kind leaves)
                    (or (and (eq kind :u32) (member expr leaves)) (and (member kind '(:u32 :f32)) (ussespv-const-p expr))))
          :cost #'spv-tile-cost :operand #'spv-operand-value :emitter #'spv-emit-step))

  (defun ussespv-float-host ()
    "the host table of a float lane: the float tiles, the sources floats"
    (list :tiles (lambda () (spv-float-tiles *ussespv-fenv*))
          :leaf-p (lambda (expr kind leaves)
                    (and (eq kind :f32) (or (member expr leaves) (ussespv-const-p expr))))
          :cost #'spv-tile-cost :operand #'spv-operand-value :emitter #'spv-emit-step))

  (defun ussespv-ssa (plan)
    "PLAN as SSA, a step that appears again its first variable; a static choice a step (%n :static test
     ssa-a ssa-b), each branch its own SSA (nil: no plan)"
    (let ((out nil) (n 0) (seen nil))
      (labels ((emit (p)
                 (cond ((eq (car p) :leaf) (second p))
                       ((cdr (assoc p seen :test #'equal)))
                       ((eq (car p) :static)
                        (let ((v (intern (format nil "%~D" (incf n)) :isel)))
                          (push (list v :static (second p) (and (third p) (ussespv-ssa (third p)))
                                      (and (fourth p) (ussespv-ssa (fourth p))))
                                out)
                          v))
                       (t (let ((args (mapcar #'emit (cddddr p))) (v (intern (format nil "%~D" (incf n)) :isel)))
                            (push (list* v (second p) args) out)
                            (push (cons p v) seen)
                            v)))))
        (if (eq (car plan) :leaf)
            (list (list :leaf (second plan)))
            (progn (emit plan) (nreverse out))))))

  (defvar *ussespv-plans* nil)
  (defvar *ussespv-uncovered* nil "the operations no tile covers, written by hand or refused (ussespvt.lisp)")

  (defun ussespv-lane-class (insn)
    (case (usse-lane-kind insn) (:f32 :f32) ((:u32 :any :pred) :u32) (t nil)))

  (defun ussespv-plans ()
    "for each USSE operation: (name kind cost ssa sources plan) with the SSA plan over lane leaves (static
     choices on the word's fields and decoded types), or cost nil"
    (or *ussespv-plans*
        (let* ((insns (isa-insn-list 'isa.usse::usse))
               (fl (remove-if-not (lambda (i) (eq (ussespv-lane-class i) :f32)) insns))
               (in (remove-if-not (lambda (i) (eq (ussespv-lane-class i) :u32)) insns))
               (ts (append (lane-tilings fl #'usse-lane-map-static (ussespv-float-host) :f32 :static-of #'usse-static-of)
                           (lane-tilings in #'usse-lane-map-static (ussespv-int-host) :u32 :static-of #'usse-static-of))))
          (setq *ussespv-uncovered* nil
                *ussespv-plans*
                (mapcar (lambda (insn)
                          (let ((x (assoc insn ts)))
                            (if (and x (second x))
                                (destructuring-bind (i cost plan params sources) x
                                  (declare (ignore i))
                                  (list (insn-name insn) (usse-lane-kind insn) cost (ussespv-ssa plan)
                                        (mapcar #'cons params sources) plan))
                                (progn (push (insn-name insn) *ussespv-uncovered*)
                                       (list (insn-name insn) (usse-lane-kind insn) nil nil nil nil)))))
                        insns)))))

  (defun ussespv-choices (plan &optional planned)
    "the number of PLAN's static choices' outcomes (PLANNED: those with a plan); PLAN shares its steps, so
     each step is counted once (a table for each of PLANNED's values)"
    (let ((memos (list (make-hash-table :test 'eq) (make-hash-table :test 'eq))))
      (labels ((count-of (p planned)
                 (multiple-value-bind (hit found) (gethash p (if planned (first memos) (second memos)))
                   (if found
                       hit
                       (let ((v (cond ((null p) (if planned 0 1))
                                      ((eq (car p) :leaf) 0)
                                      ((eq (car p) :static)
                                       (flet ((n (b) (if (and b (zerop (count-of b nil))) 1 (count-of b planned))))
                                         (+ (n (third p)) (n (fourth p)))))
                                      (t (reduce #'+ (mapcar (lambda (s) (count-of s planned)) (cddddr p)))))))
                         (when (consp p) (setf (gethash p (if planned (first memos) (second memos))) v))
                         v)))))
        (count-of plan planned))))

  (defun print-ussespv-plans ()
    (let ((ps (ussespv-plans)) (*print-pretty* nil))
      (dolist (p ps)
        (when (and (third p) (> (ussespv-choices (sixth p)) 8))
          ;; many choices (a test's operation and comparison): their count, the test checks each plan
          (format t "~(~A~) ~(~A~) [~D] ~D static choices, ~D with a plan~%" (first p) (second p) (third p)
                  (ussespv-choices (sixth p)) (ussespv-choices (sixth p) t)))
        (when (and (third p) (<= (ussespv-choices (sixth p)) 8))
          (format t "~(~A~) ~(~A~) [~D]~{ ~S~}~%" (first p) (second p) (third p)
                  (sublis (mapcar (lambda (s) (cons (car s) (list* (intern (string-downcase (symbol-name (car (cdr s)))) :keyword)
                                                                  (cddr s))))
                                  (fifth p))
                          (fourth p)))))
      (format t "usse: ~D operations, ~D covered by SPIR-V operations; by hand or refused:~{ ~(~A~)~}~%"
              (length ps) (count-if #'third ps) (mapcar #'first (remove-if #'third ps)))))

  (defun ussespv-plan-value (plan bindings)
    "PLAN's value (a lane) on BINDINGS ((variable value) ...: the lane variables, the fields, the static
     leaves as variables), each step its operation's SPIR-V semantics (src/isa/spirv, under
     *USSESPV-FENV*), each static choice evaluated; :none where a choice has no plan"
    (labels ((ty (k) (ecase k (:f32 'isa.spirv::f32) (:u32 'isa.spirv::u32) (:bool 'isa.spirv::bool)))
             (static (form) (eval `(let ,bindings (declare (ignorable ,@(mapcar #'first bindings))) ,form)))
             (value (p)
               (cond ((null p) (throw 'none :none))
                     ((eq (car p) :leaf) (let ((x (second p)))
                                           (cond ((integerp x) x)
                                                 ((assoc x bindings) (second (assoc x bindings)))
                                                 (t (ldb (byte 32 0) (static x))))))
                     ((eq (car p) :static) (value (if (static (second p)) (third p) (fourth p))))
                     (t (destructuring-bind (op rkind okinds &rest subs) (cdr p)
                          (let ((fn (eval `(function ,(isa.spirv:spv-sem-lambda op (ty rkind) :ops (mapcar #'ty okinds)
                                                                                    :fenv *ussespv-fenv*)))))
                            (apply fn (mapcar #'value subs))))))))
      (catch 'none (value plan)))))

;;; ---- the generated emitter -----------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun ussespv-leaf-form (x sources kind)
    "a plan leaf at run time: a source id (s0 s1 s2 by the source's slot), a constant vector (a static one
     computed when the word is translated)"
    (cond ((integerp x) (if (eq kind :f32) `(isa.spirv::sps-const sh 1 ,x) `(isa.spirv::sps-iconst4 sh ,x)))
          ((assoc x sources)
           (let* ((src (cdr (assoc x sources))) (k (second src)))
             (if (string= (symbol-name (car src)) "VBW-SRC") 's2 (nth (- k 1) '(s0 s1 s2)))))
          (t (if (eq kind :f32)
                 `(isa.spirv::sps-const sh 1 (ldb (byte 32 0) ,x))
                 `(isa.spirv::sps-iconst4 sh (ldb (byte 32 0) ,x))))))

  (defun ussespv-type (kind)
    (ecase kind (:f32 '(isa.spirv::sps-t-v4f32 sh)) (:u32 '(isa.spirv::sps-t-v4i32 sh)) (:bool '(isa.spirv::sps-t-v4bool sh))))

  (defun ussespv-plan-form (plan sources kind)
    "the form that writes PLAN's steps (its result a lane of KIND) into the module of SH, each step once, a
     static choice an IF -> the result's id (0 for a choice with no plan: USSESPV-COVERED says so first)"
    (let ((done nil) (bindings nil) (n 0))
      (labels ((emit (p kind)
                 (or (cdr (assoc (cons p kind) done :test #'equal))
                     (let ((form (case (car p)
                                   ((nil) 0)
                                   (:leaf (ussespv-leaf-form (second p) sources kind))
                                   (:static `(if ,(second p) ,(ussespv-plan-form (third p) sources kind)
                                                 ,(ussespv-plan-form (fourth p) sources kind)))
                                   (t (destructuring-bind (op rkind okinds &rest subs) (cdr p)
                                        (spv-emit-step (list* nil op (mapcar #'emit subs okinds))
                                                       (lambda (op) (declare (ignore op)) (ussespv-type rkind))))))))
                       (if (atom form)
                           form
                           (let ((v (intern (format nil "%~D" (incf n)) :isel)))
                             (push (list v form) bindings)
                             (push (cons (cons p kind) v) done)
                             v))))))
        (let ((result (emit plan kind)))
          (if bindings `(let* ,(reverse bindings) ,result) result)))))

  (defun ussespv-covered-form (plan)
    "1 when PLAN has a plan for the word being translated, else 0: its static choices made"
    (cond ((null plan) 0)
          ((eq (car plan) :leaf) 1)
          ((eq (car plan) :static) `(if ,(second plan) ,(ussespv-covered-form (third plan)) ,(ussespv-covered-form (fourth plan))))
          (t (let ((subs (remove 1 (mapcar #'ussespv-covered-form (cddddr plan)))))
               (cond ((null subs) 1) ((null (cdr subs)) (car subs)) (t `(logand ,@subs)))))))

  (defun ussespv-word-bindings (insn)
    "the fields of INSN from the word (INSN), and the scratch invocation (CPU), as its body names them"
    (append (list (list 'isa.usse::cpu 'cpu) (list 'isa.usse::insn 'insn))
            (mapcar (lambda (f) (list (first f) `(ldb (byte ,(third f) ,(second f)) insn))) (insn-fields insn)))))

;; (USSESPV-PLAN sh cpu index insn s0 s1 s2): the id of the result of instruction INDEX (its decoder's number,
;; the word INSN, its operands decoded in CPU) on the source ids (s0 s1 s2: the slots 1 2 3, v4f32 for a float
;; result, else v4i32), 0 when it has no plan; (USSESPV-COVERED cpu index insn): 1 when it has a plan for the
;; word; (USSESPV-KIND-OF index): 1 a float result, 2 an integer one, 3 a move (the destination's type), 4 a
;; predicate, 0 none; (USSESPV-PRED-AT cpu index insn): a predicate write's register times 4 plus its lane
(defmacro define-ussespv-emitters ()
  (let ((cases nil) (covers nil) (kinds nil) (preds nil))
    (dolist (p (ussespv-plans))
      (let* ((insn (find-insn 'isa.usse::usse (first p))) (index (insn-index insn)) (plan (sixth p))
             (class (if (eq (second p) :f32) :f32 :u32))
             (word (ussespv-word-bindings insn)))
        (flet ((in-word (form) `(let ,word (declare (ignorable ,@(mapcar #'first word))) ,form)))
          (when (third p)
            (push `(,index ,(in-word (ussespv-plan-form plan (fifth p) class))) cases)
            (push `(,index ,(in-word (ussespv-covered-form plan))) covers)
            (push `(,index ,(case (second p) (:f32 1) (:u32 2) (:pred 4) (t 3))) kinds)
            (when (eq (second p) :pred)
              (let ((w (usse-lane-write (insn-body insn))))
                (push `(,index ,(in-word `(+ (* 4 (logand ,(second w) 3)) (logand ,(third w) 3)))) preds)))))))
    `(progn
       (defun ussespv-plan (sh cpu index insn s0 s1 s2)
         "the matched SPIR-V of USSE instruction INDEX on the source ids -> the result id, 0 for none"
         (declare (type isa.spirv::spv-shader sh) (type isa.usse:usse cpu) (type s32 index) (type (unsigned-byte 64) insn)
                  (type u32 s0 s1 s2) (ignorable sh cpu insn s0 s1 s2))
         (case index ,@(reverse cases) (otherwise 0)))
       (defun ussespv-covered (cpu index insn)
         (declare (type isa.usse:usse cpu) (type s32 index) (type (unsigned-byte 64) insn) (ignorable cpu insn))
         (case index ,@(reverse covers) (otherwise 0)))
       (defun ussespv-pred-at (cpu index insn)
         (declare (type isa.usse:usse cpu) (type s32 index) (type (unsigned-byte 64) insn) (ignorable cpu insn))
         (case index ,@(reverse preds) (otherwise 0)))
       (defun ussespv-kind-of (index)
         (declare (type s32 index))
         (case index ,@(reverse kinds) (otherwise 0))))))

(define-ussespv-emitters)
