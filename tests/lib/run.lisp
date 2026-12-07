;; runs the entry of a test of lib (loopnet.lisp, net.lisp, netoff.lisp, cipher.lisp) under ctil --eval (the lowered
;; program calls it as main; ECL runs the file's own #-ctil (main))
(in-package :lib)
#+ctil (main)
