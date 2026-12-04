;; R3000A -> IA-32 (i686) in a build whose host map is (:xor #x40000000) (tests/isa/x86/map-xor.lisp): the
;; guest's accesses read (logxor a k), and the access plans hold the XOR the cover found
(in-package :isel)
(let ((*print-pretty* nil))
  (dolist (x (mips-i386-tilings 'isa.mips::r3000a))
    (when (member (first x) '(isa.mips::lw isa.mips::lbu isa.mips::sw isa.mips::sb))
      (format t "~(~A~) [~D]~{ ~(~A~)~}~%" (first x) (second x) (plan-ssa (third x))))))
(prove-report "r3000a -> i386 (xor map)"
              (prove-mips-i386 'isa.mips::r3000a
                               (remove-if-not (lambda (x) (member (first x) '(isa.mips::lw isa.mips::lbu isa.mips::sw isa.mips::sb)))
                                              (mips-i386-tilings 'isa.mips::r3000a))))
