;;;; semstack.lisp - the cases of sem.lisp for the constants, the locals and the stack instructions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *cases* nil)
  (defmacro defcases (&rest cs) `(eval-when (:compile-toplevel :load-toplevel :execute)
                                   (setq *cases* (append *cases* ',cs)))))

(defcases
  ;; -1 5 | 1L | 2.0f | 1.0d | null | -2 -300: FFFFFFFF 5, 1 0, 40000000,
  ;; 0 3FF00000, 0, FFFFFFFE FFFFFED4
  ("constants" 8 ((iconst_m1) (iconst_5) (lconst_1) (fconst_2) (dconst_1) (aconst_null) (bipush -2) (sipush -300)))
  ;; local 1 = 7 - 3 + 1000 = 1004 (#x3EC); locals 2-3 the long 1
  ("locals" 9 ((bipush 7) (istore_1) (iload_1) (lconst_1) (lstore_2) (lload_2) (iinc 1 -3) (wide iinc 1 1000)
               (wide iload 1)))
  ;; [JVMS21] 6.5.dup_x2: ..., 1, 2, 3 -> ..., 3, 1, 2, 3
  ("dup_x2" 4 ((iconst_1) (iconst_2) (iconst_3) (dup_x2)))
  ;; 6.5.dup2_x1: ..., 1, 2, 3 -> ..., 2, 3, 1, 2, 3
  ("dup2_x1" 4 ((iconst_1) (iconst_2) (iconst_3) (dup2_x1)))
  ;; 6.5.dup2_x2: ..., 1, 2, 3, 4 -> ..., 3, 4, 1, 2, 3, 4
  ("dup2_x2" 5 ((iconst_1) (iconst_2) (iconst_3) (iconst_4) (dup2_x2)))
  ;; 1 2 swap pop -> 2; a long duplicated by dup2 (Form 2): 1 0 1 0
  ("swap/pop" 4 ((iconst_1) (iconst_2) (swap) (pop)))
  ("dup2 long" 2 ((lconst_1) (dup2))))
