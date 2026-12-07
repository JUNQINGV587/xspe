;; R3000A -> IA-32: the plans of the build model's tiles, priced by its cost model, each checked against
;; the guest instruction on random inputs and proved (src/isel/mipsi386.lisp); the forms the plans hold,
;; none outside the model; and a select, which only a model with CMOVcc covers in one flags pair
(in-package :isel)
(print-mips-i386 'isa.mips::r3000a 50)
(let ((*print-pretty* nil)
      (*uwidth-leaf* (lambda (x) (and (consp x) (eq (car x) :reg) 32))))
  (with-isel-host ((isel-host :i386))
    (multiple-value-bind (cost plan)
        (cover '(if (< (:reg a) (:reg b)) (:reg a) (:reg b)) :i64 nil (make-hash-table :test 'equal))
      (format t "select (unsigned min): [~A]~{ ~(~A~)~}~%" cost (and plan (plan-ssa plan)))
      (format t "its forms:~{ ~(~A~)~}~%" (i386-plan-forms plan))))
  (format t "tiles: ~D, CMOVcc pairs among them: ~D~%" (length (i386-tiles))
          (count-if (lambda (tl) (let ((op (getf tl :op)))
                                   (and (consp op) (eq (car op) :cc)
                                        (eq (isa.i386::i386-form-class (isa.i386::i386-form (third op))) :cmov))))
                    (i386-tiles))))
;; how many of the R3000A's instructions the pair covers with this model's tiles, per instruction set
;; (mipssets.lisp)
(print-mips-coverage (format nil "r3000a -> i386 (~(~A~))" (isa.i386::i386-model)) 'isa.mips::r3000a
                     (mapcar #'first (remove-if-not #'second (mips-i386-tilings 'isa.mips::r3000a))))
