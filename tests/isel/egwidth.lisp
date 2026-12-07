;; A width bound the e-graph's store cannot keep stops with its value (egcore.lisp, +EG-ODD-WIDTH+): (ash x k) is
;; k bits wider than x, and k = 2^40 here.
(in-package :isel)
(let ((g (eg-new)))
  (eg-add g '(ash (wrap 8 (:reg a)) 1099511627776))
  (format t "the store kept a width of 2^40 bits~%"))
