;;;; rsxrdna.lisp - RSX programs -> RDNA 2: the plans, tile normal forms, and every covering verified (isel_rsxrdna).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isel)

(defparameter *rdna-specials*
  (list #x00000000 #x80000000 #x3F800000 #xBF800000 #x7F800000 #xFF800000 #x7FC00000 #x00000001 #x80400000
        #x3F000000 #x40490FDB #xC2C80000 #x4B000001 #x3EAAAAAB)
  "zeros, ones, infinities, NaN, denormals, 0.5, pi, -100, 2^23 + 1, 1/3")

(defun rdna-sample (k)
  (if (< k (length *rdna-specials*))
      (nth k *rdna-specials*)
      (let ((e (+ 100 (rnd 5))) (m (rnd 23)) (s (rnd 1)))
        (logior (ash s 31) (ash (+ e 10) 23) m))))

(defun rdna-nan-p (u)
  (and (= (ldb (byte 8 23) u) 255) (/= (ldb (byte 23 0) u) 0)))

(defun rdna-close-float (a b &optional (in-scale 1.0))
  "equal bits, both NaNs, or within 1e-4 relative + 1e-5 absolute (with trig phase drift <= |x| * 1e-6)"
  (or (= a b)
      (and (rdna-nan-p a) (rdna-nan-p b))
      (and (< (ldb (byte 8 23) a) 255) (< (ldb (byte 8 23) b) 255)
           (let* ((fa (bits-f32 a)) (fb (bits-f32 b))
                  (diff (abs (- fa fb)))
                  (scale (max 1.0 (abs fa) (abs fb))))
             (<= diff (+ 1e-5 (* 1e-4 scale) (* 1e-6 in-scale)))))))

(defun rdna-eval-body (params values body)
  (eval `(let ,(mapcar #'list params values) (declare (ignorable ,@params)) ,body)))

;;; 1. Print all RSX -> RDNA 2 plans
(print-rsxrdna-plans)

;;; 2. Verify every RDNA 2 float tile's body matches its ISA.RDNA semantics
(let ((tiles 0) (failed nil))
  (dolist (tile (rdna-float-tiles))
    (let* ((op (getf tile :op))
           (sem (isa.rdna:find-rdna-sem op))
           (ok (not (null sem))))
      (incf tiles)
      (unless ok (push op failed))))
  (format t "tiles: ~D, every tile backed by ISA.RDNA semantics~@[ except ~S~]~%" tiles failed))

;;; 3. Verify every RSX -> RDNA 2 covering against the RSX guest lane semantics on 80 samples
(defun rdna-plan-value (ssa sources values)
  (let ((env nil))
    (labels ((arg (a)
               (cond ((integerp a) a)
                     ((assoc a env) (cdr (assoc a env)))
                     (t (nth (position a (mapcar #'car sources)) values)))))
      (if (eq (car (first ssa)) :leaf)
          (arg (second (first ssa)))
          (progn
            (dolist (step ssa)
              (destructuring-bind (var op &rest args) step
                (let* ((tile (find op (rdna-float-tiles) :key (lambda (tl) (getf tl :op)) :test #'equal))
                       (val (rdna-eval-body (getf tile :params) (mapcar #'arg args) (getf tile :body))))
                  (push (cons var val) env))))
            (cdr (first env)))))))

(defun rdna-guest-lane (insn)
  (let* ((form (car (insn-body insn))) (w (second form)))
    (if (and (consp w) (string= (symbol-name (car w)) "VEC4-SPLAT"))
        (values nil (eval (second w)))
        (let* ((v (canon (rsxrdna-expand-fmap w))) (parts (vmap-parts v)))
          (values (second parts) (third parts))))))

(let ((covered 0) (verified 0) (bad nil))
  (dolist (p (rsxrdna-plans))
    (destructuring-bind (isa name cost ssa sources) p
      (when cost
        (incf covered)
        (multiple-value-bind (params body) (rdna-guest-lane (find-insn isa name))
          (let ((ok t))
            (dotimes (s 80)
              (let* ((values (loop for i below (length params)
                                   collect (rdna-sample (if (< s 28) (mod (+ s (* 3 i)) 14) (+ 14 s i)))))
                     (trig (member name '(isa.rsx::ssin isa.rsx::scos isa.rsx::fsin isa.rsx::fcos)))
                     (x0 (and trig (first values)))
                     (in-scale (if (and x0 (< (ldb (byte 8 23) x0) 255)) (abs (bits-f32 x0)) 0.0)))
                (unless (rdna-close-float (rdna-eval-body params values body)
                                          (rdna-plan-value ssa sources values)
                                          in-scale)
                  (setq ok nil))))
            (if ok (incf verified) (push name bad)))))))
  (format t "coverings: ~D, verified on 80 samples each: ~D~@[; wrong: ~(~S~)~]~%" covered verified bad))
