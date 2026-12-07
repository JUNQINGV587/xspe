;;;; alujudge.lisp - ir3's ALU semantics (src/isa/adreno/alu.lisp), judged by NIR's constant folding.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; tests/isa/adreno/nirfold.c, linked with Mesa's own libnir ([MESAFD]), folds every NIR operation that
;;;; Mesa's ir3 compiler turns into ALU instructions, on edge values and random ones, as turnip's shaders
;;;; are folded (32-bit denormals flushed; 16-bit ones too where the model flushes them), and writes the
;;;; NIR-FOLD forms below. Each is computed here through the instructions emit_alu writes for the operation,
;;;; in every way it writes it on a chip like the model (alumap.lisp's ALU-WAYS), and each way must give
;;;; NIR's value:
;;;;   the bits        an integer or a boolean; a float that is no NaN
;;;;   a NaN           where NIR's is one: which NaN an instruction gives is a device's read (NIR's is the
;;;;                   building machine's)
;;;;   a function      rcp, rsq, sqrt, log2, exp2, sin, cos: NIR's value is the C library's, the reference's
;;;;                   the core's, each the real function rounded: the same bits or two units in the last
;;;;                   place apart at most (counted together: how many are the same depends on the library)
;;;;   poison          NIR calls the result poison (a float converted outside the integer's range): the
;;;;                   semantics must say (undefined w) there, and nowhere else
;;;; Two operations are counted apart, each with its reason printed by alujudge-end.lisp: imadsh_mix16,
;;;; whose fold gives the third operand alone (README.md's erratum M-6; the value must be the low half of
;;;; the first operand times the high half of the second, shifted up 16, plus the third), and
;;;; fquantize2f16 on a model that keeps 16-bit denormals.
;;;; Every disagreement is printed where it is found.

(in-package :isa.adreno)

(defvar *aj* (list :folds 0 :values 0 :bits 0 :nan 0 :fn 0 :poison 0 :m6 0 :quantize 0 :bad 0))
(defvar *aj-ops* nil "the operations judged, each once")
(defvar *aj-ways* nil "((way . values) ...): how many values each way gave")
(defvar *aj-unwritten* nil "((op . folds) ...): the operations no way writes on a chip like the model")
(defvar *aj-said* 0)
(defvar *aj-bad-ops* nil "((op . count) ...) of the disagreements")

(defun aj-count (k) (incf (getf *aj* k)))

(defun aj-bump (key alist-symbol)
  (let ((c (assoc key (symbol-value alist-symbol) :test #'string=)))
    (if c (incf (cdr c)) (set alist-symbol (append (symbol-value alist-symbol) (list (cons key 1)))))))

(defun aj-bad (way op w srcs want got why)
  (aj-count :bad)
  (aj-bump op '*aj-bad-ops*)
  (when (< (incf *aj-said*) 40)
    (format t "~A at ~D bits of~{ ~X~}, ~A: NIR ~:[~X~;poison~*~], here ~X (~A)~%" op w srcs way (eq want :poison) want
            got why)))

(defun aj-fmt-nan-p (bits x)
  (if (= bits 32) (fnan-p :f32 x) (fnan-p :f16 x)))

(defun aj-ulps (bits a b)
  "how many values of the format lie between the floats A and B (their patterns as signed magnitudes)"
  (flet ((line (x) (let ((m (ldb (byte (1- bits) 0) x))) (if (logbitp (1- bits) x) (- m) m))))
    (abs (- (line a) (line b)))))

(defun nir-fold-mode (f16-flush)
  "the folds that follow were made with 16-bit denormals flushed (1) or kept (0): the model's must be the same"
  (unless (eq (= f16-flush 1) (ir3-f16-flushes-p))
    (error "the folds were made with 16-bit denormals ~:[kept~;flushed~] (nirfold's FP16-FLUSH ~D); the model ~(~A~) ~
            has them ~:[kept~;flushed~]" (= f16-flush 1) f16-flush (adreno-model) (ir3-f16-flushes-p))))

(defun aj-judge (way map op w srcs want)
  (let* ((kind (second (alu-entry op map)))
         (fbits (ecase kind ((:f32 :fn32) 32) ((:f16 :fn16) 16) ((:f :fn) w) (:int nil)))
         (got (progn (setq *undefined* 0)
                     (funcall (alu-function op w map) (first srcs) (or (second srcs) 0) (or (third srcs) 0))))
         (undef (/= *undefined* 0)))
    (setq *undefined* 0)
    (aj-count :values)
    (aj-bump way '*aj-ways*)
    (cond ((eq want :poison)
           (if undef (aj-count :poison) (aj-bad way op w srcs want got "no (undefined w) where NIR has poison")))
          (undef (aj-bad way op w srcs want got "(undefined w) where NIR has a value"))
          ((and fbits (aj-fmt-nan-p fbits want))
           (if (aj-fmt-nan-p fbits got) (aj-count :nan) (aj-bad way op w srcs want got "NIR's is a NaN")))
          ((and (member kind '(:fn :fn32 :fn16)) (not (aj-fmt-nan-p fbits got)) (<= (aj-ulps fbits got want) 2))
           (aj-count :fn))
          ((= got want) (aj-count :bits))
          ((string= op "imadsh_mix16")
           ;; NIR's fold: the third operand. The instruction's value: the product's middle term, added to it.
           (if (and (= want (third srcs))
                    (= got (ldb (byte 32 0) (+ (ash (* (ldb (byte 16 0) (first srcs)) (ash (second srcs) -16)) 16)
                                               (third srcs)))))
               (aj-count :m6)
               (aj-bad way op w srcs want got "neither NIR's third operand nor the middle term's sum")))
          ((and (string= op "fquantize2f16") (not (ir3-f16-flushes-p))
                (fsubnormal-p :f16 (fcvt :f16 :f32 :rne (fdaz :f32 (first srcs)))) (= (logand want #x7FFFFFFF) 0))
           (aj-count :quantize))
          (t (aj-bad way op w srcs want got "the values differ")))))

(defun nir-fold (op w srcs want)
  (aj-count :folds)
  (pushnew op *aj-ops* :test #'string=)
  (let ((ways (alu-ways-of op)))
    ;; an operation no way writes on a chip like the model (sdot without a compliant dp4acc) is counted by name
    (unless ways (aj-bump op '*aj-unwritten*))
    (dolist (way ways)
      (aj-judge (first way) (second way) op w srcs want))))
