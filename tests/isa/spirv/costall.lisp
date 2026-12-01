;;;; costall.lisp - every committed SPIR-V cost model: sample operations, the generic one's rows.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.spirv)

(dolist (model (sort (remove-if-not (lambda (m) (eq (costm-isa m) :spirv)) *cost-models*)
                     #'string< :key #'costm-name))
  (format t "~(~a~):" (costm-name model))
  (dolist (op '(("OpIAdd" i32) ("OpIMul" i32) ("OpBitwiseAnd" i32) ("OpUDiv" u32) ("OpFAdd" f32)
                ("OpFAdd" f64) ((glsl Sqrt) f32) ("OpLoad" i32) ("OpStore" i32)))
    (format t " ~a" (or (spv-op-cost-units (first op) (second op) :model model) "-")))
  (terpri))

;; the generic model: each row, its price, latency and how many models gave it
(let ((m (find-cost-model 'generic-gpu)))
  (format t "generic-gpu: ~(~a~)~%" (getf (costm-props m) :ucas-median))
  (dolist (class (sort (cost-model-classes m) #'string<))
    (let ((e (cost-class-entry m class)))
      (format t "  ~(~a~) ~a lat ~a ~(~a~)~%" class (cost-rtp e) (cost-lat e) (cost-src e)))))
