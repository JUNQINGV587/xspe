;;;; cost.lisp - Verify AIR cost models (air-generic-gpu and air-apple-m5).
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.air)

(defun show-air-cost (model op type &rest keys)
  (multiple-value-bind (e class how) (apply #'air-op-cost op type :model model keys)
    (format t "~(~a~) ~a ~(~a~)~@[ ~(~s~)~]: ~(~a~) ~(~a~), "
            model op type keys (or class "-") how)
    (if e
        (format t "cost ~a lat ~a ~(~a~) units ~d~%"
                (cost-rtp e) (cost-lat e) (cost-src e) (cost-units e))
        (format t "unavailable~%"))))

(dolist (m '(air-generic-gpu air-apple-m5))
  (format t "model ~(~a~): ~a~%" m (costm-doc (find-cost-model m)))
  (show-air-cost m "add" 'i32)
  (show-air-cost m "add" 'v4i32)
  (show-air-cost m "udiv" 'u32)
  (show-air-cost m "udiv" 'u32 :const t)
  (show-air-cost m "fadd" 'f32)
  (show-air-cost m "fadd" 'f16)
  (show-air-cost m "fadd" 'f64)
  (show-air-cost m "fmul" 'v4f32)
  (show-air-cost m "air.fma" 'f16)
  (show-air-cost m "air.sqrt" 'f32)
  (show-air-cost m "air.exp2" 'f32)
  (show-air-cost m "air.pow" 'f32)
  (show-air-cost m "fcmp.olt" 'i1)
  (show-air-cost m "air.sample_texture_2d" 'v4f32)
  (show-air-cost m "air.read_texture_2d" 'v4f32)
  (show-air-cost m "air.dfdx" 'v4f32)
  (show-air-cost m "air.wg.barrier" 'void)
  (show-air-cost m "air.simdgroup.barrier" 'void)
  (multiple-value-bind (priced total sem-priced sem) (air-cost-coverage m)
    (format t "~(~a~) coverage: ~d/~d ops priced, ~d/~d with semantics~%"
            m priced total sem-priced sem)))
