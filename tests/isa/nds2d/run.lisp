;; runs the entry of line.lisp under ctil --eval (the lowered program calls it
;; as main; ECL runs the file's own #-ctil (main))
(in-package :isa.nds2d)
#+ctil (main)
