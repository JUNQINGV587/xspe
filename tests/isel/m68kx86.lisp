;; m68000 -> x86-64: every instruction of *m68k-x86-groups* covered by the
;; generic front (src/isel/m68kx86.lisp), verified on 50 random inputs and
;; proved by SAT (exact register results and 16-bit SR/CCR updates).
(in-package :isel)
(print-m68k-x86 50)
(print-m68k-x86-proofs)
