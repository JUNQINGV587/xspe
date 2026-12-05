;; a wait's strength is :strong or :weak (src/core/wait.lisp)
(in-package :core)
(defwait wt-bad :clock host-real-usec :strength :firm)
