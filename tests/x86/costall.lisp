;;;; costall.lisp - every committed x86-64 cost model: sample forms, what each lacks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :lps3.x86)

(dolist (model (sort (remove-if-not (lambda (m) (eq (costm-isa m) :x86)) *cost-models*)
                     #'string< :key #'costm-name))
  (format t "~(~a~):" (costm-name model))
  (dolist (name '(add.r/m64.r64 imul.r64.r/m64 div.r/m64 vpaddd.ymm.ymm.ymm/m256
                  vpshufb.xmm.xmm.xmm/m128 vpmulld.xmm.xmm.xmm/m128 vfmadd231ps.xmm.xmm.xmm/m128))
    (format t " ~a" (or (x86-form-cost-units name model) "-")))
  (multiple-value-bind (priced total sem-priced sem lacking) (x86-cost-coverage model)
    (declare (ignore priced total sem-priced sem))
    (format t "; lacks ~d priced forms~%" lacking)))
