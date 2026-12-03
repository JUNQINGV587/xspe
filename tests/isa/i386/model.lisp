;;;; model.lisp - the IA-32 model's forms: which exist, and that no code can name one the model hasn't.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded after one model (i486, i586 or i686, tests/isa/i386/tests.cmake). For each form: its features
;;;; are the model's or it has no function (the guest decodes it to #UD) and I386-FORM-INDEX refuses it at
;;;; transpile time (the emitter can't name it: I386-FORM-REFUSAL, which the macro signals; the test
;;;; i386_refuse checks the signal). Prints the model's features and its forms by feature.

(in-package :isa.i386)

(format t "model ~(~A~): ~(~S~), -march=~A~%" (i386-model) (i386-model-features) (model-prop (i386-model) :march))

(defvar *present* 0)
(defvar *absent* 0)
(defvar *bad* 0)

(dolist (f (i386-form-list))
  (let ((in (i386-form-in-model-p f)))
    (if in (incf *present*) (incf *absent*))
    ;; a function exactly when the model has the form (and its Operation is read)
    (unless (eq (and (x86f-fn f) t) (and in (not (x86f-unread f)) t))
      (incf *bad*)
      (format t "FAIL ~(~A~): in the model ~A, function ~A~%" (x86f-name f) in (x86f-fn f)))
    ;; the index of an absent form is refused when the macro expands
    (unless in
      (let ((refused (i386-form-refusal f)))
        (unless refused
          (incf *bad*)
          (format t "FAIL ~(~A~): its index is not refused~%" (x86f-name f)))))))

;; the forms by the features they need, present or absent
(defvar *by* nil)
(dolist (f (i386-form-list))
  (dolist (k (or (x86f-cpuid f) '(:base)))
    (let ((e (assoc k *by*)))
      (unless e (setq e (list k 0 0)) (push e *by*))
      (if (i386-form-in-model-p f) (incf (second e)) (incf (third e))))))
(dolist (e (sort *by* #'string< :key (lambda (e) (symbol-name (car e)))))
  (format t "  ~(~A~): ~D present, ~D absent~%" (first e) (second e) (third e)))
(format t "~D forms present, ~D absent, ~D failures~%" *present* *absent* *bad*)
