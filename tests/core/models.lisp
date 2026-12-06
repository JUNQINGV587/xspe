;; a build's models of one family (src/core/model.lisp: define-model-family, model-isa-of, with-family-models):
;; a toy family of two models whose files name one ISA, the second taking its own; each instruction defined
;; under both ISAs, resolved for each model; an executor and a step for each model, made by WITH-FAMILY-MODELS

(in-package :core)

(define-model-family duo)
(defmodel duo-a :family duo :isa duo :features (:wide))
(defmodel duo-b :family duo :isa duo :features ())

(defstruct (duo-cpu (:conc-name duo-))
  (r 0 :type (unsigned-byte 16)))

;; each model's ISA, as its definer would make it
(defmacro define-duo-isas ()
  `(progn ,@(mapcar (lambda (m) `(defisa ,(model-isa-of m 'duo) :width 16 :endian :big :state duo-cpu))
                    (family-models 'duo))))
(define-duo-isas)

;; an instruction defined once per model: INC adds 1, and 255 more on a model with :wide
(defmacro defduo (name encoding &body body)
  `(progn ,@(mapcar (lambda (m) `(definsn ,(model-isa-of m 'duo) ,name ,encoding ,@body)) (family-models 'duo))))
(defduo inc "0001 ............" (setf (duo-r cpu) (wrap 16 (+ (duo-r cpu) (feature-case (:wide 256) (t 1))))))
(defduo nop "0000 ............" nil)

;; an executor and a step for each model
(defun duo-illegal (cpu insn) (declare (ignore cpu)) (format t "illegal ~4,'0X~%" insn))
(with-family-models (m duo)
  `(define-executor ,(intern (format nil "~A-EXECUTE" (symbol-name m)) :core) ,(model-isa-of m 'duo)
     :illegal duo-illegal))
(with-family-models (m duo)
  `(defun ,(intern (format nil "~A-STEP" (symbol-name m)) :core) (cpu)
     (declare (type duo-cpu cpu))
     (,(intern (format nil "~A-EXECUTE" (symbol-name m)) :core) cpu #x1000)))

(format t "models ~(~{~A~^ ~}~)~%" (family-models 'duo))
(format t "isas ~(~A ~A~)~%" (model-isa-of 'duo-a 'duo) (model-isa-of 'duo-b 'duo))
(format t "isa models ~(~A ~A~)~%" (isa-model (model-isa-of 'duo-a 'duo)) (isa-model (model-isa-of 'duo-b 'duo)))
(format t "instructions ~(~{~A~^ ~} / ~{~A~^ ~}~)~%"
        (mapcar #'insn-name (isa-insn-list (model-isa-of 'duo-a 'duo)))
        (mapcar #'insn-name (isa-insn-list (model-isa-of 'duo-b 'duo))))
(let ((a (make-duo-cpu)) (b (make-duo-cpu)))
  (duo-a-step a)
  (duo-b-step b)
  (duo-b-step b)
  (format t "duo-a after one inc ~A, duo-b after two ~A~%" (duo-r a) (duo-r b)))
