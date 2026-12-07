;;;; alujudge-end.lisp - the counts of tests/isa/adreno/alujudge.lisp, after NIR's folds.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.adreno)

(let ((unreached (remove-duplicates
                  (loop for way in (alu-ways)
                        append (loop for e in (second way)
                                     unless (member (first e) *aj-ops* :test #'string=) collect (first e)))
                  :test #'string=)))
  (format t "model ~(~A~) (16-bit denormals ~:[kept~;flushed~]): ~D folds of ~D NIR operations, ~D values judged ~
             (~{~A~^; ~}): ~D the same bits, ~D a NaN for a NaN, ~D values of functions the same or within two ~
             units in the last place, ~D poison and undefined here; ~D disagree~:{ (~A ~D)~}~%"
          (adreno-model) (ir3-f16-flushes-p) (getf *aj* :folds) (length *aj-ops*) (getf *aj* :values)
          (mapcar (lambda (c) (format nil "~A ~D" (car c) (cdr c))) *aj-ways*)
          (getf *aj* :bits) (getf *aj* :nan) (getf *aj* :fn) (getf *aj* :poison) (getf *aj* :bad)
          (mapcar (lambda (c) (list (car c) (cdr c))) *aj-bad-ops*))
  (format t "imadsh_mix16: ~D values where NIR gives its third operand alone and madsh.m16 (and the scalar ALU's ~
             shr.b, mull.u, shl.b, add.u) the low half of the first times the high half of the second, shifted up ~
             16, plus the third~%"
          (getf *aj* :m6))
  (format t "fquantize2f16: ~D folds where the half is a denormal the model keeps, so the two conversions give ~
             it back where NIR gives zero~%"
          (getf *aj* :quantize))
  (format t "folds of operations no way writes on a chip like the model:~:[ none~;~:*~:{ ~A ~D~}~]~%"
          (mapcar (lambda (c) (list (car c) (cdr c))) *aj-unwritten*))
  (format t "operations of the maps NIR's folds did not reach:~:[ none~;~:*~{ ~A~}~]~%" unreached))
