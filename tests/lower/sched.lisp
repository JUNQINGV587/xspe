;; the scheduler lowered to C: the multi-thread programs of
;; tests/sys/ps3/lv2/schedprg.lisp run by the generated program and by ECL, printing the same
(in-package :sys.ps3.lv2)

(defvar *cpu* (make-ppu))
(declaim (type ppu *cpu*))

(define-entry main "lps3_main" ()
  (run-program-a *cpu*)
  (run-program-b *cpu*)
  (run-program-c *cpu*))

#-ctil (main)
