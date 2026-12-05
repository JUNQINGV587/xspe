;;;; gpus.lisp - a GPU's chip, family and cost model (src/isa/vk/gpus.lisp): the table holds together, each model
;;;; it names is a committed SPIR-V model, and tests/isa/vk/gpucases.lisp (loaded after this) gives each case's
;;;; model and why
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.vk)

(let ((devices 0) (models nil))
  (maphash (lambda (k v) (declare (ignore k)) (incf devices) (when (second v) (pushnew (second v) models)))
           *gpu-devices*)
  (dolist (f *gpu-families*) (when (third f) (pushnew (third f) models)))
  (dolist (c *gpu-chips*) (when (third c) (pushnew (third c) models)))
  (format t "~a drivers, ~a families, ~a chips, ~a devices, ~a names~%" (length *gpu-drivers*)
          (length *gpu-families*) (length *gpu-chips*) devices (length *gpu-names*))
  (dolist (m (sort (mapcar #'string-downcase (mapcar #'string models)) #'string<))
    (format t "model ~a: ~a~%" m (if (find-cost-model m nil) "a committed SPIR-V model" "NO SUCH MODEL"))))

(defmacro gpu-case (vendor device name model why)
  `(gpu-case-check ,vendor ,device ,name ',model ,why))

(defun gpu-case-check (vendor device name model why)
  "VENDOR DEVICE NAME's model and why against MODEL and WHY: one line, and its difference when they differ"
  (multiple-value-bind (m w) (vk-gpu-cost-model vendor device name)
    (if (and (string-equal (string m) (string model)) (string= w why))
        (format t "ok ~(~a~): ~a~%" m w)
        (format t "WRONG ~(~a~): ~a~%  wanted ~(~a~): ~a~%" m w model why))))
