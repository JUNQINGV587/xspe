;; runs the entry of ctralias.lisp under ctil --eval (the lowered program calls it as main; ECL runs the file's own
;; #-ctil (main))
(in-package :sys.ctr)
#+ctil (main)
