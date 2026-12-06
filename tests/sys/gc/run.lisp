;; runs the entry of low.lisp under ctil --eval (the lowered program calls it
;; as main; ECL runs the file's own #-ctil (main))
(in-package :sys.gc)
#+ctil (main)
