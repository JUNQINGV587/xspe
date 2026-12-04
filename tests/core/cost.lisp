;;;; cost.lisp - the generic CPU model (src/core/cost/generic.lisp) and pricing by semantics.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :core)

(let ((m (find-cost-model 'generic-cpu)))
  (format t "generic-cpu: ~(~a~) ~(~a~), median of ~{~a~^ ~}~%" (costm-isa m) (costm-role m)
          (getf (costm-props m) :ucas-median))
  (dolist (row (getf (costm-props m) :kinds))
    (let ((x (cost-class-entry m (car row) :x)) (y (cost-class-entry m (car row) :y)))
      (format t "  ~(~a~) from~{ ~(~a~)~}: lat ~a rtp ~a uops ~a ~(~a~) units ~d~@[ (:y units ~d)~]~%"
              (car row) (cdr row) (cost-lat x) (cost-rtp x) (cost-uops x) (cost-src x) (cost-units x)
              (cost-units y)))))

;; kinds by semantics, and the price: the dearest operation
(dolist (body '(((set-reg gpr rd (wrap 64 (+ (reg gpr rs1) (reg gpr rs2)))))
                ((set-reg gpr rd (wrap 64 (ash (reg gpr rs1) (wrap 6 (reg gpr rs2))))))
                ((set-reg gpr rd (mem 64 (+ (reg gpr rs1) (i-imm)))))
                ((set-mem 64 (+ (reg gpr rs1) (s-imm)) (reg gpr rs2)))
                ((when (/= (reg gpr rs1) (reg gpr rs2)) (branch-to (pc-rel (b-imm)))))
                ((set-reg gpr rd (wrap 64 (* (reg gpr rs1) (reg gpr rs2)))))
                ((set-reg gpr rd (sext 32 (truncate (sext 32 (reg gpr rs1)) (sext 32 (reg gpr rs2))))))
                ((set-reg gpr rd (truncate (reg gpr rs1) (reg gpr rs2))))
                ((set-reg gpr rd (b2i (< (reg gpr rs1) (reg gpr rs2)))))
                ((set-reg fpr rd (fdiv :f64 rm (reg fpr rs1) (reg fpr rs2))))
                ((set-reg fpr rd (fsqrt :f32 rm (reg fpr rs1))))
                ((set-reg gpr rd (reg gpr rs1)))
                ((set-reg gpr rd 'mem))))
  (multiple-value-bind (e kind) (cost-sem-entry body)
    (format t "~s: ~(~a~) -> ~(~a~) units ~d~%" body (cost-sem-kinds body) kind (cost-units e))))

;; the walker sees a load in a LET's bindings, a load inside an ISA's own
;; macro (expanded) and a load in a COND clause's test; before, the three
;; bodies priced as :alu
(defpackage :costt (:use :common-lisp))
(defmacro costt::ld64 (a) `(mem 64 ,a))
(dolist (body '(((let ((v (mem 64 (reg gpr rs1)))) (set-reg gpr rd v)))
                ((set-reg gpr rd (costt::ld64 (reg gpr rs1))))
                ((cond ((= (mem 8 (reg gpr rs1)) 0) (set-reg gpr rd 0))))
                ;; a constant power of two: a mask and a shift, not a divide
                ((set-reg gpr rd (mod (reg gpr rs1) 32)))
                ((set-reg gpr rd (floor (reg gpr rs1) 8)))
                ((set-reg gpr rd (mod (reg gpr rs1) 24)))))
  (multiple-value-bind (e kind) (cost-sem-entry body)
    (format t "~s: ~(~a~) -> ~(~a~) units ~d~%" body (cost-sem-kinds body) kind (cost-units e))))
