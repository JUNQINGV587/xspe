;; SPU -> IA-32 (i686): a 128-bit register as four words of 32 bits, each covered by the i686's tiles,
;; priced by the p6 cost model; every word's plan proved against the guest's semantics
;; (src/isel/spui386.lisp)
(in-package :isel)
(print-spu-i386)
