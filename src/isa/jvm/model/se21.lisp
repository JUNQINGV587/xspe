;;;; se21.lisp - the JVM of Java SE 21: class file version 65.0, the edition the description follows.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS21]: the instruction set of chapter 6. Its instructions are those
;;;; of Java SE 17 (se17.lisp).

(in-package :isa.jvm)

(defjvmmodel se21
  :doc "JVM of Java SE 21 (class file 65.0)"
  :features (:indy :super-always :bool-narrow :strict-only)
  :max-major 65 :max-minor 0)
