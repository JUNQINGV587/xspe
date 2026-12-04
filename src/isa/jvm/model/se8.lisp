;;;; se8.lisp - the JVM of Java SE 8: class file version 52.0, ACC_SUPER always set.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; [JVMS8] 4.1: "In Java SE 8 and above, the Java Virtual Machine
;;;; considers the ACC_SUPER flag to be set in every class file".

(in-package :isa.jvm)

(defjvmmodel se8
  :doc "JVM of Java SE 8 (class file 52.0)"
  :features (:indy :super-always)
  :max-major 52 :max-minor 0)
