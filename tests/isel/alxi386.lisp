;; Allegrex -> IA-32 (i686): the plans of the model's tiles, priced by its cost model, each checked against
;; the guest instruction on random inputs and proved (src/isel/mipsi386.lisp, the pair of a 32-bit MIPS);
;; then how many of the Allegrex's instructions the pair covers, per instruction set (mipssets.lisp)
(in-package :isel)
(print-mips-i386 'isa.mips::allegrex 50)
(print-mips-coverage (format nil "allegrex -> i386 (~(~A~))" (isa.i386::i386-model)) 'isa.mips::allegrex
                     (mapcar #'first (remove-if-not #'second (mips-i386-tilings 'isa.mips::allegrex))))
