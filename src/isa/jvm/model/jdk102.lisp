;;;; jdk102.lisp - the JVM of JDK 1.0.2: class file version 45.3, jsr and ret, no invokedynamic.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS1]: the first edition, the instruction set of JDK 1.0.2 (class
;;;; file version 45.3). Its floating point is FP-strict throughout: the
;;;; extended-exponent value sets came with 1.2 ([JVMS8] 2.8.2).

(in-package :isa.jvm)

(defjvmmodel jdk102
  :doc "JVM of JDK 1.0.2 (class file 45.3)"
  :features ()
  :max-major 45 :max-minor 3)
