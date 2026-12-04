;;;; se7.lisp - the JVM of Java SE 7: class file version 51.0, invokedynamic.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS7] 6.5.invokedynamic; [JVMS21] 4.9.1: a class file of 51.0 or
;;;; above holds no jsr, jsr_w or ret (a loader check, model.lisp).

(in-package :isa.jvm)

(defjvmmodel se7
  :doc "JVM of Java SE 7 (class file 51.0): invokedynamic"
  :features (:indy)
  :max-major 51 :max-minor 0)
