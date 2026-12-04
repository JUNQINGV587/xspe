;;;; se9.lisp - the JVM of Java SE 9: class file version 53.0, booleans narrowed by bastore and ireturn.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS9] 6.5.bastore: "If the arrayref refers to an array whose
;;;; components are of type boolean, then the int value is narrowed by taking
;;;; the bitwise AND of value and 1"; [JVMS8] has no such sentence.

(in-package :isa.jvm)

(defjvmmodel se9
  :doc "JVM of Java SE 9 (class file 53.0): boolean narrowing"
  :features (:indy :super-always :bool-narrow)
  :max-major 53 :max-minor 0)
