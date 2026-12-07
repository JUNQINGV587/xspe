;; VR4300 (an HLE build's) -> IA-32 (i486): each instruction with one GPR result, its register halves
;; covered by the i486's tiles, priced by the intel486 cost model; every plan proved against the
;; guest's semantics (src/isel/mipsi386.lisp, "The VR4300: 64-bit registers in two halves")
(in-package :isel)
(print-mips-rec :i386 'isa.mips::vr4300)
(print-mips-rec-branches :i386 'isa.mips::vr4300)
(print-mips-rec-loads :i386 'isa.mips::vr4300)
