;; the normalized vocabulary (docs/norm.md) on the test ISA of nisa.lisp:
;; what the forms expand to for the ISA in scope, and a program run

(in-package :core)

(defun tidy-gensyms (x)
  "X with its uninterned symbols named #:G1 #:G2 ... in order of appearance
   (gensym counters depend on what else expanded)"
  (let ((seen nil))
    (labels ((walk (y)
               (cond ((and (symbolp y) y (null (symbol-package y)))
                      (or (cdr (assoc y seen))
                          (let ((g (make-symbol (format nil "G~D" (1+ (length seen))))))
                            (push (cons y g) seen)
                            g)))
                     ((consp y) (cons (walk (car y)) (walk (cdr y))))
                     (t y))))
      (walk x))))

(defun show (form)
  (let ((*isa-context* 'nrm))
    (format t "~S~%  => ~S~%" form (tidy-gensyms (macroexpand-1 form)))))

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

(format t "~&-- topic 2: flags as registers~%")
(show '(reg-field flags z))
(show '(reg-field flags crf 1))
(show '(reg-field flags crf i))
(show '(set-reg-field flags c x))
(show '(set-reg-fields flags c x z y))
(show '(set-reg-field flags (crf i) x))

(format t "~&-- topic 3: exceptions~%")
(show '(raise :overflow))
(show '(raise :address-error :address a :access :store))
(format t "kinds ~S~%" (exception-kinds 'nrm))

(defun nrm-dump (cpu)
  (format t "gpr ~{~8,'0X~^ ~}~%" (coerce (nrm-gpr cpu) 'list))
  (format t "wide ~{~16,'0X~^ ~}~%" (coerce (nrm-wide cpu) 'list))
  (format t "vi ~{~4,'0X~^ ~} acc ~8,'0X~%" (coerce (nrm-vi cpu) 'list) (nrm-acc cpu))
  (format t "flags ~8,'0X badaddr ~8,'0X~%" (nrm-flags cpu) (nrm-badaddr cpu)))

(let ((cpu (make-nrm)))
  (let ((i 0))
    (dolist (w *nrm-prog*)
      (nrm-execute cpu w)
      (unless (= (nrm-exc cpu) 0)
        (format t "exception ~D at ~D~%" (nrm-exc cpu) i)
        (setf (nrm-exc cpu) 0))
      (incf i)))
  (nrm-dump cpu))
