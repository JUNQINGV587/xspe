;;;; se17.lisp - the JVM of Java SE 17: class file version 61.0, every floating-point operation FP-strict.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS21] 2.8 and 4.6 (ACC_STRICT only from 46 to 60): from Java SE 17
;;;; on there is one floating-point semantics.

(in-package :isa.jvm)

(defjvmmodel se17
  :doc "JVM of Java SE 17 (class file 61.0): FP-strict only"
  :features (:indy :super-always :bool-narrow :strict-only)
  :max-major 61 :max-minor 0)
