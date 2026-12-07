;;;; alujudge-end.lisp - the counts of tests/isa/adreno/alujudge.lisp, after NIR's folds.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(let ((unmapped (remove-if (lambda (e) (member (first e) *aj-ops* :test #'string=)) *alu-map*)))
  (format t "model ~(~A~) (16-bit denormals ~:[kept~;flushed~]): ~D folds of ~D NIR operations judged: ~D the same ~
             bits, ~D a NaN for a NaN, ~D values of functions the same or within two units in the last place, ~D poison and undefined ~
             here; ~D disagree~:{ (~A ~D)~}~%"
          (adreno-model) (ir3-f16-flushes-p) (getf *aj* :folds) (length *aj-ops*) (getf *aj* :bits) (getf *aj* :nan)
          (getf *aj* :fn) (getf *aj* :poison) (getf *aj* :bad)
          (mapcar (lambda (c) (list (car c) (cdr c))) (sort (copy-list *aj-bad-ops*) #'string< :key #'car)))
  (format t "imadsh_mix16: ~D folds where NIR gives its third operand alone and madsh.m16 here the value of ~
             emit_alu's scalar expansion (shr.b, mull.u, shl.b, add.u): ~D of them~%"
          (getf *aj* :m6) (getf *aj* :m6-same))
  (format t "fquantize2f16: ~D folds where the half is a denormal the model keeps, so the two conversions give ~
             it back where NIR gives zero~%"
          (getf *aj* :quantize))
  (format t "operations of the map NIR's folds did not reach:~:[ none~;~:*~{ ~A~}~]~%" (mapcar #'first unmapped)))
