;; A capacity of the e-graph's store reached stops with the capacity named, with its value (egcore.lisp,
;; +EG-TODO+): six axioms that each match every one of 12000 classes are 72000 merges in one round.
(in-package :isel)
(let ((g (eg-new)) (*eg-matches* 100000))
  (dotimes (i 12000) (eg-add g i))
  (eg-saturate g :rounds 1 :limit 100000
                 :axioms (mapcar (lambda (op) (list op '(x) 'x (list op 'x) nil)) '(f1 f2 f3 f4 f5 f6)))
  (format t "the store took 72000 merges in one round~%"))
