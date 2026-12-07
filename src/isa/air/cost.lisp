;;;; cost.lisp - Cost classes and pricing for AIR shader operations.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Maps every AIR operation and air.* intrinsic to its ucas cost class,
;;;; scaling by component count and f64 / f16 rates when the model prices
;;;; them, mirroring src/isa/spirv/cost.lisp.

(in-package :isa.air)

(defparameter *air-unpriced-class* :idiv
  "Fallback cost class for operations with no measured entry.")

(defun air-op-class (op type &optional (model *cost-gpu*))
  "-> ucas cost class for AIR OP with result TYPE under MODEL, and factor."
  (let ((name (airo-name (air-find-op op)))
        (m (find-cost-model model)))
    (multiple-value-bind (comp width) (air-comp type)
      (flet ((listed (c fallback) (if (cost-class-entry m c) c fallback))
             (is (&rest names) (member name names :test #'string=)))
        (cond
          ((is "add" "sub" "air.abs.s") (values :iadd 1))
          ((is "mul") (values :imul 1))
          ((is "udiv") (values :idiv 1))
          ((is "sdiv") (values :sdiv 1))
          ((is "urem") (values :irem 1))
          ((is "srem") (values :srem 1))
          ((is "shl" "lshr" "ashr") (values :shift 1))
          ((is "and" "or" "xor" "not") (values :logic 1))
          ((is "air.clz" "air.ctz" "air.popcount") (values :bitcnt 1))
          ((is "air.reverse_bits") (values (listed :brev :bitcnt) 1))
          ((is "air.mulhi.u" "air.mulhi.s") (values (listed :mulhi :imul) 1))
          ((is "air.min.u" "air.max.u" "air.min.s" "air.max.s"
               "air.fmin" "air.fmax")
           (values :minmax 1))
          ((is "air.clamp.u" "air.clamp.s" "air.fclamp" "air.saturate")
           (values :minmax 2))
          ((or (and (>= (length name) 5) (string= (subseq name 0 5) "icmp."))
               (and (>= (length name) 5) (string= (subseq name 0 5) "fcmp."))
               (is "air.isnan" "air.isinf"))
           (values :cmp 1))
          ((is "select") (values :select 1))
          ((is "bitcast") (values :bitcast 1))
          ((is "trunc" "zext" "sext" "fptoui" "fptosi" "uitofp" "sitofp"
               "fptrunc" "fpext" "air.floor" "air.ceil" "air.trunc" "air.rint" "air.fract")
           (values :conv 1))
          ((is "fadd" "fsub" "fneg" "air.fabs")
           (values (if (and (eq comp :float) (= width 16) (cost-class-entry m :hadd)) :hadd :fadd) 1))
          ((is "fmul")
           (values (if (and (eq comp :float) (= width 16) (cost-class-entry m :hmul)) :hmul :fmul) 1))
          ((is "air.fma")
           (values (if (and (eq comp :float) (= width 16) (cost-class-entry m :hfma)) :hfma :fmul) 1))
          ((is "air.dot") (values :fmul 1))
          ((is "fdiv" "frem") (values :fdiv 1))
          ((is "air.sqrt") (values :fsqrt 1))
          ((is "air.pow") (values :fpow 1))
          ((is "air.rsqrt" "air.exp" "air.exp2" "air.log" "air.log2" "air.sin" "air.cos")
           (values :ftrans 1))
          ((is "air.read_texture_2d") (values :tex-fetch 1))
          ((is "air.sample_texture_1d" "air.sample_texture_2d" "air.sample_texture_2d_lod"
               "air.sample_texture_2d_bias" "air.sample_texture_2d_grad"
               "air.sample_texture_3d" "air.sample_texture_cube"
               "air.sample_compare_texture_2d" "air.gather_texture_2d")
           (values :tex-sample 1))
          ((is "air.dfdx" "air.dfdy") (values :sg-deriv 1))
          ((is "air.wg.barrier") (values :barrier 1))
          ((is "air.simdgroup.barrier") (values (listed :simdgroup-barrier :barrier) 1))
          (t (values nil 1)))))))

(defun air-op-cost (op type &key const (model *cost-gpu*))
  "-> cost-entry of AIR OP producing TYPE under MODEL, its class, and source (:ucas/:unpriced)."
  (let ((m (find-cost-model model)))
    (multiple-value-bind (class factor) (air-op-class op type m)
      (let ((how :ucas))
        (when (and class const (member class '(:idiv :sdiv :irem :srem)))
          (setq class (cdr (assoc class '((:idiv . :idivk) (:sdiv . :sdivk)
                                          (:irem . :iremk) (:srem . :sremk))))))
        (unless class
          (setq class *air-unpriced-class* how :unpriced factor 1))
        (let ((e (cost-class-entry m class)))
          (if (null e)
              (values nil class how)
              (multiple-value-bind (comp width n) (air-comp type)
                (let* ((f64-entry (cost-class-entry m :f64))
                       (f64 (if (and f64-entry (eq comp :float) (= width 64)
                                     (member class '(:fadd :fmul :fdiv :fsqrt :ftrans :fpow)))
                                (cost-rtp f64-entry)
                                1))
                       (scale (* factor (or n 1) f64)))
                  (values (if (= scale 1)
                              e
                              (make-cost-entry :lat (cost-lat e) :rtp (* scale (cost-rtp e))
                                               :uops (cost-uops e) :ports (cost-ports e)
                                               :src (cost-src e)))
                          class how)))))))))

(defun air-op-cost-units (op type &rest keys)
  (cost-units (apply #'air-op-cost op type keys)))

(defun air-cost-coverage (&optional (model *cost-gpu*))
  "-> priced-ops, total-ops, priced-with-sem, total-with-sem."
  (let ((priced 0) (total 0) (sem-priced 0) (sem 0))
    (dolist (o *air-op-list*)
      (let ((class (air-op-class (airo-name o) 'f32 model)))
        (incf total)
        (when (airo-sem o) (incf sem))
        (when class
          (incf priced)
          (when (airo-sem o) (incf sem-priced)))))
    (values priced total sem-priced sem)))
