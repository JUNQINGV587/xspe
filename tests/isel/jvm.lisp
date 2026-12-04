;; JVM -> JVM: SE 21 as its own host and as JDK 1.0.2's; the coverings
;; with the stack tiles of src/isel/jvm.lisp, not verified (jvmjvm.lisp)
(in-package :isel)
(print-jvm-jvm 'isa.jvm::se21 'isa.jvm::se21)
(print-jvm-jvm 'isa.jvm::jdk102 'isa.jvm::se21)
