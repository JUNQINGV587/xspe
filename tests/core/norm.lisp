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

(format t "~&-- topic 4: control flow~%")
(show '(branch-to x))
(show '(pc-rel off))
(show '(link-address))
(show '(nullify))
(show '(step-begin))
(show '(step-end))

(format t "~&-- topic 5: lanes~%")
(defparameter *v* #x00112233445566778899AABBCCDDEEFF)
(format t "~{~X~^ ~}~%"
        (list (lane-le 8 *v* 0) (lane-be 8 *v* 0) (lane-le 32 *v* 1) (lane-be 16 *v* 1)
              (lane-be 16 #x1122334455667788 0 64) (lane-le 16 #x1122334455667788 0)))
(format t "~X~%~X~%" (set-lane-le 8 *v* 0 #xAB) (set-lane-be 32 *v* 0 0))
(format t "~X~%~X~%" (vlanes-le 16 4 (i) (+ i 1)) (vlanes-be 32 (i) i))

(format t "~&-- topic 6: undefined values~%")
(show '(model-choice 0 "the Cell gives 0"))
(format t "undefined ~D~%" *undefined*)

(defun nrm-dump (cpu)
  (format t "gpr ~{~8,'0X~^ ~}~%" (coerce (nrm-gpr cpu) 'list))
  (format t "wide ~{~16,'0X~^ ~}~%" (coerce (nrm-wide cpu) 'list))
  (format t "vi ~{~4,'0X~^ ~} acc ~8,'0X~%" (coerce (nrm-vi cpu) 'list) (nrm-acc cpu))
  (format t "flags ~8,'0X badaddr ~8,'0X~%" (nrm-flags cpu) (nrm-badaddr cpu)))

(let ((cpu (make-nrm)))
  ;; step by pc: the fall-through, the instruction, the chain forward (an
  ;; exception is printed and passed over)
  (let ((prog (coerce *nrm-prog* 'vector)) (steps 0))
    (loop while (and (< (nrm-pc cpu) (length prog)) (< steps 500))
          do (with-isa (nrm) (step-begin))
             (nrm-execute cpu (aref prog (nrm-pc cpu)))
             (unless (= (nrm-exc cpu) 0)
               (format t "exception ~D at ~D~%" (nrm-exc cpu) (nrm-pc cpu))
               (setf (nrm-exc cpu) 0))
             (with-isa (nrm) (step-end))
             (incf steps))
    (format t "steps ~D pc ~D undefined ~D~%" steps (nrm-pc cpu) *undefined*))
  (nrm-dump cpu))
