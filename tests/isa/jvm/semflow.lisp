;;;; semflow.lisp - the cases of sem.lisp for the branches, the switches, jsr and ret.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; By hand: the loop sums 0 .. 9 = 45 (#x2D) in 98 steps (4, 9 per turn,
;;;; 3 for the exit test, 1); a tableswitch of 1 .. 3 on 2 takes its second
;;;; label (20 = #x14), on 7 its default (99 = #x63), at the code offsets 1
;;;; and 2 (padding 2 and 1); lookupswitch on -5 the pair (-5 b); jsr pushes
;;;; the address after it (#x10003), which ret takes from local 1.

(in-package :isa.jvm)

(defcases
  ("loop" 98 ((iconst_0) (istore_1) (iconst_0) (istore_2)
              top (iload_2) (bipush 10) (if_icmpge done) (iload_1) (iload_2) (iadd) (istore_1) (iinc 2 1) (goto top)
              done (iload_1)))
  ("tableswitch" 5 ((iconst_2) (tableswitch d 1 (a b c))
                    a (bipush 10) (goto e) b (bipush 20) (goto e) c (bipush 30) (goto e) d (bipush 99) e (nop)))
  ("tableswitch default" 6 ((nop) (bipush 7) (tableswitch d 1 (a b c))
                            a (bipush 10) (goto e) b (bipush 20) (goto e) c (bipush 30) (goto e) d (bipush 99) e (nop)))
  ("tableswitch low -1" 5 ((iconst_m1) (tableswitch d -1 (a b)) a (bipush 10) (goto e) b (bipush 20) (goto e)
                           d (bipush 99) e (nop)))
  ("lookupswitch" 5 ((bipush -5) (lookupswitch d ((10 a) (-5 b))) a (bipush 10) (goto e) b (bipush 20) (goto e)
                     d (bipush 99) e (nop)))
  ("lookupswitch default" 4 ((iconst_3) (lookupswitch d ((10 a) (-5 b))) a (bipush 10) (goto e) b (bipush 20)
                             (goto e) d (bipush 99) e (nop)))
  ("jsr ret" 7 ((jsr sub) (bipush 7) (goto end) sub (astore_1) (iconst_1) (ret 1) end (nop)))
  ("iflt ifnonnull" 8 ((iconst_m1) (iflt yes) (iconst_0) (goto e) yes (iconst_1)
                        e (aconst_null) (ifnonnull no) (iconst_1) (goto f) no (iconst_0) f (nop)))
  ("goto_w" 2 ((goto_w e) (iconst_0) e (iconst_5))))
