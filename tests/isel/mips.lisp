;; MIPS -> MIPS: the R5900 as its own host (the identity) and as the host of
;; the R3000A (the PS1's code on the PS2's EE); every covering checked
;; against the guest instruction on random inputs (src/isel/mipsmips.lisp)
(in-package :isel)
(print-mips-mips 'isa.mips::r5900 'isa.mips::r5900 50)
(print-mips-mips 'isa.mips::r3000a 'isa.mips::r5900 50)
;; how many of each model's instructions the pair covers, per instruction set (mipssets.lisp)
(dolist (guest '(isa.mips::r5900 isa.mips::r3000a))
  (print-mips-coverage (format nil "~(~A~) -> r5900" guest) guest
                       (mapcar #'first (remove-if-not #'second (mips-mips-tilings guest 'isa.mips::r5900)))))
