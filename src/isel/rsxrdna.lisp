;;;; rsxrdna.lisp - RSX programs -> RDNA 2: each RSX shader operation covered by RDNA 2 float VALU tiles, as emitters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The pair front-end of the RSX's vertex and fragment programs
;;;; (src/isa/rsx/vp.lisp, fp.lisp) as a guest and AMD RDNA 2 (src/isa/rdna)
;;;; as a host, over the generic matcher (match.lisp, tile.lisp), mirroring
;;;; src/isel/rsxspv.lisp.
;;;;
;;;; At build time, for every RSX operation whose semantics is a lane map
;;;; of its sources, the lane body is covered by the RDNA 2 float VALU tiles
;;;; (rdna.lisp :rdna-float), priced by the RDNA cost model. The cheapest
;;;; cover becomes a branch of a generated emitter (DEFINE-RSXRDNA-EMITTERS):
;;;; C99, after ctil, that writes the matched RDNA 2 VOP3A instructions via
;;;; ISA.RDNA's build-time encoder (no assembler in the path) for one scalar
;;;; component of one decoded RSX instruction at run time.

(in-package :isel)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(rsxrdna-plans print-rsxrdna-plans define-rsxrdna-emitters))

  (dolist (m '("VP-SRC" "VP-SRCX" "FP-SRC" "FP-SRCX" "VP-VEC-WRITE" "VP-SCA-WRITE" "FP-WRITE"))
    (pushnew m *vocabulary-macros* :test #'string=))

  (defparameter *rsxrdna-isas* '(isa.rsx::rsx-vpv isa.rsx::rsx-vps isa.rsx::rsx-fp))

  (defun rsxrdna-expand-fmap (form)
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((eq (car form) 'fmap) (rsxrdna-expand-fmap (macroexpand-1 form)))
          (t (mapcar #'rsxrdna-expand-fmap form))))

  (defun rsxrdna-source-leaf-p (x)
    (and (consp x) (member (symbol-name (car x)) '("VP-SRC" "VP-SRCX" "FP-SRC" "FP-SRCX") :test #'string=)))

  (defun rsxrdna-flat (form)
    (cond ((atom form) form)
          ((eq (car form) 'quote) form)
          ((member (car form) '(let let*))
           (let ((body (car (last form))) (env nil))
             (dolist (b (second form))
               (push (cons (first b) (rsxrdna-flat (if (eq (car form) 'let*) (sublis env (second b)) (second b))))
                     env))
             (rsxrdna-flat (sublis env body))))
          ((eq (car form) 'cond)
           (let ((clauses (rest form)))
             (cond ((null clauses) (error "rsxrdna: a COND with no clause that always holds"))
                   ((eq (first (first clauses)) t) (rsxrdna-flat (second (first clauses))))
                   (t `(if ,(rsxrdna-flat (first (first clauses))) ,(rsxrdna-flat (second (first clauses)))
                           ,(rsxrdna-flat (cons 'cond (rest clauses))))))))
          (t (mapcar #'rsxrdna-flat form))))

  (defun rsxrdna-lane-map (insn)
    "-> lane params, lane body, source forms for INSN, or nil if not a lane map"
    (let ((v (lane-write (insn-body insn) '("VP-VEC-WRITE" "VP-SCA-WRITE" "FP-WRITE"))))
      (cond ((null v) nil)
            ((and (consp v) (string= (symbol-name (car v)) "VEC4-SPLAT")
                  (or (integerp (second v)) (and (consp (second v)) (eq (car (second v)) 'fconst))))
             (values '(constant)
                     (if (integerp (second v)) (second v) (f32-bits (float (third (second v)) 1.0)))
                     '(nil)))
            (t (multiple-value-bind (params body sources)
                   (lane-map (canon (rsxrdna-expand-fmap v))
                             (mapcar (lambda (f) (cons (first f) (third f))) (insn-fields insn))
                             :operand-p #'rsxrdna-source-leaf-p)
                 (and params (values params (rsxrdna-flat body) sources)))))))

  (defun rsxrdna-plan-ssa (plan)
    "PLAN as SSA with shared subexpressions bound once"
    (let ((out nil) (n 0) (seen nil))
      (labels ((emit (p)
                 (cond ((eq (car p) :leaf) (second p))
                       ((cdr (assoc p seen :test #'equal)))
                       (t (let ((args (mapcar #'emit (cddddr p)))
                                (v (intern (format nil "%~D" (incf n)) :isel)))
                            (push (list* v (second p) args) out)
                            (push (cons p v) seen)
                            v)))))
        (emit plan)
        (nreverse out))))

  (defvar *rsxrdna-plans-cache* nil)

  (defun rsxrdna-plans ()
    "for each RSX shader operation: (isa name cost ssa sources) over :rdna-float tiles"
    (or *rsxrdna-plans-cache*
        (setq *rsxrdna-plans-cache*
              (loop for isa in *rsxrdna-isas*
                    append (let ((ts (lane-tilings (isa-insn-list isa) #'rsxrdna-lane-map (rdna-float-host) :f32)))
                             (mapcar (lambda (insn)
                                       (let ((x (assoc insn ts)))
                                         (if x
                                             (destructuring-bind (i cost plan params sources) x
                                               (declare (ignore i))
                                               (list isa (insn-name insn) cost
                                                     (and cost
                                                          (if (eq (car plan) :leaf)
                                                              (list (list :leaf (second plan)))
                                                              (rsxrdna-plan-ssa plan)))
                                                     (mapcar #'cons params sources)))
                                             (list isa (insn-name insn) nil nil nil))))
                                     (isa-insn-list isa)))))))

  (defun print-rsxrdna-plans ()
    (let ((ps (rsxrdna-plans)) (*print-pretty* nil))
      (dolist (p ps)
        (when (third p)
          (format t "~(~A ~A~) [~D]~{ ~S~}~%" (first p) (second p) (third p)
                  (sublis (mapcar (lambda (s)
                                    (cons (car s)
                                          (list* (intern (string-downcase (symbol-name (car (cdr s)))) :keyword)
                                                 (cddr s))))
                                  (fifth p))
                          (fourth p)))))
      (dolist (isa *rsxrdna-isas*)
        (let ((mine (remove isa ps :key #'first :test-not #'eq)))
          (format t "~(~A~): ~D operations, ~D covered by RDNA 2 operations; by hand:~{ ~(~A~)~}~%"
                  isa (length mine) (count-if #'third mine)
                  (mapcar #'second (remove-if #'third mine)))))))

  ;; ---- build-time RDNA 2 VOP3A emitter generation -------------------------------------------------

  (defun rsxrdna-vop3-dwords (op nargs)
    "build-time VOP3A base dwords (lo hi) for RDNA 2 opcode OP with NARGS sources zeroed"
    (multiple-value-bind (w n)
        (apply #'isa.rdna::rdna-encode-vop3 (intern (string-upcase op) :isa.rdna) :vdst 0
               (loop for k in '(:src0 :src1 :src2) repeat nargs append (list k 0)))
      (unless (= n 2) (error "rsxrdna: VOP3 form of ~A is ~D dwords" op n))
      (list (ldb (byte 32 0) w) (ldb (byte 32 32) w))))

  (defun rsxrdna-step-form (step sources)
    "compile-time Lisp form emitting one SSA step onto RDNA 2 translator RX (rsxrdnat.lisp)"
    (destructuring-bind (var op &rest args) step
      (let* ((tile (or (find op (rdna-float-tiles) :key (lambda (tl) (getf tl :op)) :test #'equal)
                       (error "rsxrdna: unknown tile ~S" op)))
             (nargs (length args))
             (cmp (if (eq (getf tile :rkind) :bool) 1 0))
             (bmask (loop for k from 0 for ok in (getf tile :okinds) sum (if (eq ok :bool) (ash 1 k) 0))))
        (destructuring-bind (lo hi) (rsxrdna-vop3-dwords op nargs)
          (labels ((arg (a)
                     (cond ((integerp a) `(rx-const-vgpr rx ,a))
                           ((and (symbolp a) (char= (char (symbol-name a) 0) #\%)) a)
                           (t (let* ((src (cdr (assoc a sources))) (k (second src)))
                                (nth k '(s0 s1 s2)))))))
            (let ((ea (mapcar #'arg args)))
              (list var
                    `(rx-valu rx ,lo ,hi ,cmp ,nargs ,bmask
                              ,(or (first ea) 0) ,(or (second ea) 0) ,(or (third ea) 0)))))))))

  (defun rsxrdna-case-body (ssa sources)
    "emit the matched RDNA 2 plan for one scalar component -> result VGPR operand (256 + v)"
    (if (eq (car (first ssa)) :leaf)
        (let ((x (second (first ssa))))
          (if (integerp x)
              `(rx-const-vgpr rx ,x)
              (let* ((src (cdr (assoc x sources))) (k (second src)))
                (nth k '(s0 s1 s2)))))
        (let ((binds (mapcar (lambda (st) (rsxrdna-step-form st sources)) ssa)))
          `(let* ,binds ,(first (car (last ssa))))))))

;; (define-rsxrdna-emitters): for each RSX ISA, defines:
;;   (RSXRDNA-PLAN-<ISA> rx index s0 s1 s2) -> VGPR operand id (256 + v) of result, or 0 if not covered
;;   (RSXRDNA-USES-<ISA> index) -> bitmask of sources (bits 0..2) and scalar-x flag (bits 4..6)
(defmacro define-rsxrdna-emitters ()
  (let ((plans (rsxrdna-plans)) (forms nil))
    (dolist (isa *rsxrdna-isas*)
      (let ((fn (intern (format nil "RSXRDNA-PLAN-~A" (symbol-name isa)) :isel))
            (uses (intern (format nil "RSXRDNA-USES-~A" (symbol-name isa)) :isel))
            (cases nil) (use-cases nil))
        (dolist (insn (isa-insn-list isa))
          (let ((p (find-if (lambda (p) (and (eq (first p) isa) (eq (second p) (insn-name insn)))) plans))
                (mask 0))
            (labels ((walk (x)
                       (when (consp x)
                         (if (and (symbolp (car x))
                                  (member (symbol-name (car x)) '("VP-SRC" "VP-SRCX" "FP-SRC" "FP-SRCX") :test #'string=))
                             (let ((k (second x)))
                               (setq mask (logior mask (ash 1 k)))
                               (when (member (symbol-name (car x)) '("VP-SRCX" "FP-SRCX") :test #'string=)
                                 (setq mask (logior mask (ash 1 (+ 4 k))))))
                             (mapc #'walk x)))))
              (walk (insn-body insn)))
            (push `(,(insn-index insn) ,mask) use-cases)
            (when (and p (third p))
              (push `(,(insn-index insn) ,(rsxrdna-case-body (fourth p) (fifth p))) cases))))
        (push `(defun ,fn (rx index s0 s1 s2)
                 (declare (type rsx-rdna rx) (type (signed-byte 32) index) (type u32 s0 s1 s2) (ignorable rx s0 s1 s2))
                 (case index ,@(nreverse cases) (otherwise 0)))
              forms)
        (push `(defun ,uses (index)
                 (declare (type (signed-byte 32) index))
                 (case index ,@(nreverse use-cases) (otherwise 0)))
              forms)))
    `(progn ,@(nreverse forms))))
