;; runs the entry (draw.lisp, hle.lisp, gaps.lisp) under ctil --eval (the lowered program calls it
;; as main; ECL runs the file's own #-ctil (main))
(in-package :isa.rdp)
#+ctil (main)
