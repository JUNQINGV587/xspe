;; runs the entry of x87trans.lisp under ctil --eval (the lowered program calls it as main; ECL runs the
;; file's own #-ctil (main), so not here again)
(in-package :isa.i386)
#+ctil (main)
