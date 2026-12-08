;; The C bitcode on x86-64 (src/isel/cbcx86.lisp): every instruction's plan, run against the bitcode's
;; own semantics on random samples, then proved by SAT
(in-package :isel)

(print-cbc-x86 64)
(print-cbc-x86-proofs)
