;;;; se6.lisp - the JVM of Java SE 6: class file version 50.0, the first with StackMapTable.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS21] 4.1 table 4.1-A: Java SE 6 is major version 50. Its
;;;; instructions are those of [JVMS1]; StackMapTable and the type-checking
;;;; verifier (out of the kit's scope) are what it adds. From 1.2 to 16 a
;;;; method without ACC_STRICT may use the extended-exponent value sets
;;;; ([JVMS8] 2.8.2); the kit computes FP-strict (model.lisp).

(in-package :isa.jvm)

(defjvmmodel se6
  :doc "JVM of Java SE 6 (class file 50.0)"
  :features ()
  :max-major 50 :max-minor 0)
