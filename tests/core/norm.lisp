;; the normalized vocabulary (docs/norm.md) on the test ISA of nisa.lisp:
;; what the forms expand to for the ISA in scope, and a program run

(in-package :core)

(defun show (form)
  (let ((*isa-context* 'nrm))
    (format t "~S~%  => ~S~%" form (macroexpand-1 form))))

(format t "~&-- topic 1: register files~%")
(format t "files ~S~%" (regs-files 'nrm))
(show '(reg gpr n))
(show '(reg vi n))
(show '(reg acc))
(show '(set-reg gpr rd v))
(show '(set-reg wide rd v))
(show '(set-reg-ext wide rd 32 v :sign))
(show '(set-reg-ext wide rd 32 v :zero))
(show '(set-reg-ext wide rd 16 v :keep))
(show '(set-reg-ext gpr rd 32 v :sign))

(defun nrm-dump (cpu)
  (format t "gpr ~{~8,'0X~^ ~}~%" (coerce (nrm-gpr cpu) 'list))
  (format t "wide ~{~16,'0X~^ ~}~%" (coerce (nrm-wide cpu) 'list))
  (format t "vi ~{~4,'0X~^ ~} acc ~8,'0X~%" (coerce (nrm-vi cpu) 'list) (nrm-acc cpu)))

(let ((cpu (make-nrm)))
  (dolist (w *nrm-prog*) (nrm-execute cpu w))
  (nrm-dump cpu))
