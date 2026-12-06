;; runs the entry of loopnet.lisp under ctil --eval (the lowered program calls it as main; ECL runs the file's own
;; #-ctil (main))
(in-package :lib)
#+ctil (main)
