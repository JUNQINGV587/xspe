;;;; semarith.lisp - the cases of sem.lisp for int, long, float and double arithmetic and the conversions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The expected values, from [JVMS21] 6.5 and [JLS21] 15.17, by hand:
;;;; Integer.MIN_VALUE / -1 = MIN_VALUE, MIN_VALUE % -1 = 0, -7 / 2 = -3,
;;;; -7 % 2 = -1; a shift by 33 is a shift by 1; 5.0f % 3.0f = 2.0f
;;;; (40000000), -5 % 3 = -2 (C0000000), 3 % 2 = 1 (3F800000; IEEE's
;;;; remainder would be -1); NaN to int is 0, 2^62f to int is MAX_VALUE,
;;;; -2^63 to int MIN_VALUE, 2^63 to long Long.MAX_VALUE, -1.5f to int -1;
;;;; (byte) 200 = -56, (char) -1 = 65535, (short) 32768 = -32768; 2^24 + 1
;;;; to float rounds to even, 2^24 (4B800000).

(in-package :isa.jvm)

(defcases
  ("idiv overflow" 5 ((iconst_1) (bipush 31) (ishl) (iconst_m1) (idiv)))
  ("irem overflow" 5 ((iconst_1) (bipush 31) (ishl) (iconst_m1) (irem)))
  ;; ArithmeticException: an F of fixture.lisp, which no handler of main takes:
  ;; the thread halts (2) with it uncaught, pc at idiv (+02), the stack as it was
  ("idiv by 0" 3 ((iconst_5) (iconst_0) (idiv)))
  ("lrem by 0" 3 ((lconst_1) (lconst_0) (lrem)))
  ("truncation" 6 ((bipush -7) (iconst_2) (idiv) (bipush -7) (iconst_2) (irem)))
  ("shifts" 9 ((iconst_1) (bipush 33) (ishl) (bipush -8) (iconst_1) (ishr) (bipush -8) (bipush 28) (iushr)))
  ("ldiv overflow" 6 ((lconst_1) (bipush 63) (lshl) (iconst_m1) (i2l) (ldiv)))
  ("lcmp lmul" 7 ((lconst_0) (lconst_1) (lcmp) (iconst_m1) (i2l) (dup2) (lmul)))
  ("fcmpl NaN" 7 ((fconst_1) (fconst_2) (fdiv) (fconst_0) (fconst_0) (fdiv) (fcmpl)))
  ("fcmpg NaN" 7 ((fconst_1) (fconst_2) (fdiv) (fconst_0) (fconst_0) (fdiv) (fcmpg)))
  ("frem" 15 ((iconst_5) (i2f) (iconst_3) (i2f) (frem) (bipush -5) (i2f) (iconst_3) (i2f) (frem)
              (iconst_3) (i2f) (iconst_2) (i2f) (frem)))
  ("drem" 5 ((iconst_5) (i2d) (iconst_3) (i2d) (drem)))
  ("f2i NaN, big" 9 ((fconst_0) (fconst_0) (fdiv) (f2i) (lconst_1) (bipush 62) (lshl) (l2f) (f2i)))
  ("d2i d2l limits" 10 ((lconst_1) (bipush 63) (lshl) (l2d) (dup2) (d2i) (dup_x2) (pop) (dneg) (d2l)))
  ("f2i -1.5" 6 ((iconst_3) (i2f) (fconst_2) (fdiv) (fneg) (f2i)))
  ("i2b i2c i2s" 8 ((sipush 200) (i2b) (iconst_m1) (i2c) (iconst_1) (bipush 15) (ishl) (i2s)))
  ("i2f even" 6 ((iconst_1) (bipush 24) (ishl) (iconst_1) (iadd) (i2f)))
  ("fneg 0" 2 ((fconst_0) (fneg))))
