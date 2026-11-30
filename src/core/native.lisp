;;;; native.lisp - host facts for code that writes host machine code.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A recompiler (src/rec) writes machine code that reads and writes the
;;;; lowered C structs and calls lowered C functions. Two facts only the C
;;;; that ctil emits knows:
;;;;
;;;;   (slot-offset type slot)   the byte offset of SLOT in TYPE's C struct
;;;;   (entry-address name)      the host address of entry NAME (define-entry)
;;;;
;;;; A Lisp running the description (ECL, ctil --eval) runs no host code, so
;;;; both are 0 there: code written with them is data, never executed.

(in-package :core)

(defmacro slot-offset (type slot)
  #+ctil `(%slot-offset ',type ',slot)
  #-ctil (progn type slot 0))

(defmacro entry-address (name)
  #+ctil `(%entry-address ',name)
  #-ctil (progn name 0))
