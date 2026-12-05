;;;; pica.lisp - the PICA200 as a host: its shader instructions as tiles, a lane expression covered and assembled.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The host layer of the PICA's shader units (src/isa/pica). Its tiles are
;;;; made from its own semantics, the lane maps of guest-pica.lisp, never by
;;;; hand: each instruction that writes an FMAP of f32 lanes is a tile whose
;;;; body is its lane body (ADD, MUL with the PICA's product, MAD, MADI,
;;;; MAX, MIN, SGE, SLT, FLR, MOV ...). An instruction that reads only its
;;;; source's x (RCP, RSQ, EX2, LG2) is no lane map and no tile.
;;;;
;;;; Kinds: every value is an :f32 lane. The register an operand comes from
;;;; is the encoding's: a 5-bit source field reaches the inputs v0-v15 and
;;;; the temporaries r0-r15, a 7-bit one the float uniforms c0-c95 too
;;;; (ops.lisp's PICA-REGISTER). A leaf of class :uniform (a constant, a
;;;; value given per draw) binds only to a 7-bit field: *BIND-TARGET*
;;;; refuses it elsewhere, so the cover finds MUL then ADD where MAD cannot
;;;; take two uniforms. The prices are the PICA cost model's (src/isa/pica/
;;;; cost.lisp: one instruction a cycle).
;;;;
;;;;   (pica-cover expr '((p . :input) (k . :uniform) (b . :uniform)))  -> cost, plan
;;;;   (pica-program plan out inputs uniforms)  -> the program's words and its operand descriptor
;;;;
;;;; PICA-PROGRAM assembles a plan with ASM.LISP's encoder: each node's
;;;; result in a temporary, the root's in output OUT; the inputs and
;;;; uniforms by the registers the caller gives; one operand descriptor
;;;; (xyzw everywhere), then END.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(pica-tiles pica-cover pica-program *pica-leaf-classes*))

  (defvar *pica-tiles* nil)

  (defun pica-tiles ()
    "the tiles of the PICA's lane-map instructions: (:op name :rkind :f32 :params :okinds :body :widths
     ((param . source field width) ...) :sources ((param . source number) ...))"
    (or *pica-tiles*
        (setq *pica-tiles*
              (loop for insn in (isa-insn-list 'isa.pica::pica)
                    for (params body args) = (multiple-value-list (pica-lane-map insn))
                    when (and params
                              (notany (lambda (a) (string= (symbol-name (car a)) "PICA-SRCX")) args))
                      collect (list :op (insn-name insn) :rkind :f32 :params params
                                    :okinds (mapcar (constantly :f32) params) :body body
                                    :widths (loop for p in params for a in args
                                                  collect (cons p (third (find (symbol-name (third a)) (insn-fields insn)
                                                                               :key (lambda (f) (symbol-name (first f)))
                                                                               :test #'string=))))
                                    :sources (loop for p in params for a in args collect (cons p (second a))))))))

  (defvar *pica-leaf-classes* nil "((leaf . :input or :uniform) ...) of the expression being covered")

  (defun pica-leaf-p (expr kind leaves)
    "a free operand: a lane variable, or a constant's bits (a uniform)"
    (and (eq kind :f32) (or (member expr leaves) (integerp expr))))

  (defun pica-uniform-p (x)
    (or (integerp x) (eq (cdr (assoc x *pica-leaf-classes*)) :uniform)))

  (defun pica-bind-target (tile var kind subtree)
    "a uniform reaches only a 7-bit source field"
    (declare (ignore kind))
    (if (and (pica-uniform-p subtree) (/= (cdr (assoc var (getf tile :widths))) 7))
        :reject
        subtree))

  (defun pica-tile-cost (op kind)
    "the PICA cost model's price of instruction OP (cost.lisp), 1 without one"
    (declare (ignore kind))
    (let ((f (find-symbol "PICA-INSN-COST-UNITS" :isa.pica)))
      (if (and f (fboundp f)) (funcall f op) 1)))

  (define-isel-host :pica
    :tiles pica-tiles :leaf-p pica-leaf-p :cost pica-tile-cost :bind-target pica-bind-target)

  ;; Identities the cover may use on the PICA, declared here and bound only while the PICA is covered: a
  ;; sum and a product are the same with their operands swapped (core's fadd and fmul give the default NaN
  ;; for any NaN operand: src/core/float.lisp), and so is the PICA's product (its lane body, inlined, is
  ;; symmetric in A and B: float.lisp's PICA-MUL-LANE). A 5-bit source field then takes the other operand.
  (defparameter *pica-rewrites*
    (list (list 'fadd-commutes '(a b) '(fadd :f32 :rne a b) '(fadd :f32 :rne b a))
          (list 'fmul-commutes '(a b) '(fmul :f32 :rne a b) '(fmul :f32 :rne b a))
          (let ((m (lambda (a b) (canon (pica-inline-lanes `(isa.pica::pica-mul-lane ,a ,b))))))
            (list 'pica-mul-commutes '(a b) (explicit-conditions (funcall m 'a 'b)) (explicit-conditions (funcall m 'b 'a))))))

  (defun pica-cover (expr classes)
    "-> cost and plan of the cheapest cover of the f32 lane expression EXPR by PICA instructions; CLASSES
     ((leaf . :input or :uniform) ...) its free operands"
    (let ((*pica-leaf-classes* classes) (*uwidth-leaf* nil) (*rewrites* (append *rewrites* *pica-rewrites*)))
      (with-isel-host ((isel-host :pica))
        (cover (canon (pica-inline-lanes expr)) :f32 (mapcar #'car classes) (make-hash-table :test 'equal)))))

  (defun pica-program (plan out inputs uniforms)
    "PLAN's instructions: each node's result in a temporary (r0 up), the root's in output register OUT (0-15);
     INPUTS ((leaf . v register 0-15) ...), UNIFORMS ((leaf or constant bits . c register 0-95) ...) -> the
     words, END last, and the operand descriptor 0 they use (all xyzw)"
    (let ((words nil) (next 0))
      (labels ((reg (p)
                 ;; a source operand's register number: v k, r k (#x10 + k), c k (#x20 + k)
                 (if (eq (car p) :leaf)
                     (let ((x (second p)))
                       (cond ((assoc x inputs) (cdr (assoc x inputs)))
                             ((assoc x uniforms :test #'equal) (+ #x20 (cdr (assoc x uniforms :test #'equal))))
                             (t (error "pica-program: no register for the leaf ~S" x))))
                     (+ #x10 (node p nil))))
               (node (p root)
                 (destructuring-bind (op kind okinds &rest kids) (rest p)
                   (declare (ignore kind okinds))
                   (let* ((tile (find op (pica-tiles) :key (lambda (tl) (getf tl :op))))
                          (srcs (mapcar #'reg kids))
                          (dest (if root out (+ #x10 (prog1 next (incf next)))))
                          (fields (list :dest dest :desc 0 :addr 0)))
                     (loop for param in (getf tile :params) for r in srcs
                           do (setq fields (list* (intern (format nil "SRC~D" (cdr (assoc param (getf tile :sources)))) :keyword)
                                                  r fields)))
                     (push (apply #'isa.pica:pica-assemble op fields) words)
                     (if root dest (- dest #x10))))))
        (if (eq (car plan) :leaf)
            (push (isa.pica:pica-assemble 'isa.pica::mov :dest out :src1 (reg plan) :src2 0 :desc 0 :addr 0) words)
            (node plan t))
        (push (isa.pica:pica-assemble 'isa.pica::end) words)
        (values (nreverse words) (isa.pica:pica-opdesc-word))))))
