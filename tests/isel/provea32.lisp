;; AArch32 -> x86-64: every covering of tests/isel/a32names.lisp proved by
;; SAT against the guest's semantics (src/isel/a32x86p.lisp)
(in-package :isel)
(print-a32-x86-proofs)
