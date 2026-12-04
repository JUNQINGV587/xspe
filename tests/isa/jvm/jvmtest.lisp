;;;; jvmtest.lisp - our own test class JvmTest, as Jasmin-like forms: what the class tests assemble.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A class file of version 49.0 (Java 5: no StackMapTable needed, jsr and
;;;; ret allowed, [JVMS21] 4.9.1, 4.10) written by hand, no javac. Its main
;;;; prints, one per line, through java.lang.System.out:
;;;;
;;;;   xspe jvm                     ldc of a String
;;;;   45                           sum(10): a loop
;;;;   2432902008176640000          fact(20): recursion, lmul
;;;;   20 99                        sw(2), sw(7): tableswitch
;;;;   1 0                          look(-5), look(3): lookupswitch
;;;;   3 -1                         div(7, 2), div(1, 0): ArithmeticException caught
;;;;   -1980                        fmod(): (int) (5f % 3f * 10) + (int) (-5d % 3d * 10) * 100
;;;;   -2147483648                  Integer.MIN_VALUE / -1
;;;;   0 9223372036854775807        (int) (0f / 0f), (long) 1e30f
;;;;   30                           arr(): an int[5] of squares, summed
;;;;   7                            sub(): jsr and ret
;;;;   42                           new JvmTest, putfield, invokevirtual get()
;;;;   1 -56 2 5                    fcmpg of NaN, (byte) 200, 1 << 33, a static field
;;;;
;;;; The same bytes, written to a file, run on a JDK's java print the same
;;;; (README.md of src/isa/jvm, "Checks").

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *jvmtest*
    (flet ((print-int (&rest value)
             `((getstatic (:field "java/lang/System" "out" "Ljava/io/PrintStream;")) ,@value
               (invokevirtual (:method "java/io/PrintStream" "println" "(I)V"))))
           (print-long (&rest value)
             `((getstatic (:field "java/lang/System" "out" "Ljava/io/PrintStream;")) ,@value
               (invokevirtual (:method "java/io/PrintStream" "println" "(J)V")))))
      `(:name "JvmTest" :super "java/lang/Object" :major 49 :minor 0 :access #x21
        :fields ((#x0008 "count" "I") (#x0000 "v" "I"))
        :methods
        ((#x0001 "<init>" "()V" :stack 1 :locals 1
          :code ((aload_0) (invokespecial (:method "java/lang/Object" "<init>" "()V")) (return)))
         (#x0001 "get" "()I" :stack 1 :locals 1
          :code ((aload_0) (getfield (:field "JvmTest" "v" "I")) (ireturn)))
         (#x0009 "sum" "(I)I" :stack 2 :locals 3
          :code ((iconst_0) (istore_1) (iconst_0) (istore_2)
                 top (iload_2) (iload_0) (if_icmpge done) (iload_1) (iload_2) (iadd) (istore_1) (iinc 2 1) (goto top)
                 done (iload_1) (ireturn)))
         (#x0009 "fact" "(I)J" :stack 4 :locals 1
          :code ((iload_0) (iconst_1) (if_icmpgt rec) (lconst_1) (lreturn)
                 rec (iload_0) (i2l) (iload_0) (iconst_1) (isub) (invokestatic (:method "JvmTest" "fact" "(I)J"))
                 (lmul) (lreturn)))
         (#x0009 "sw" "(I)I" :stack 1 :locals 1
          :code ((iload_0) (tableswitch d 1 (a b c))
                 a (bipush 10) (ireturn) b (bipush 20) (ireturn) c (bipush 30) (ireturn) d (bipush 99) (ireturn)))
         (#x0009 "look" "(I)I" :stack 1 :locals 1
          :code ((iload_0) (lookupswitch d ((-5 a) (1000 b)))
                 a (iconst_1) (ireturn) b (iconst_2) (ireturn) d (iconst_0) (ireturn)))
         (#x0009 "div" "(II)I" :stack 2 :locals 2
          :code (s (iload_0) (iload_1) (idiv) e (ireturn) h (pop) (iconst_m1) (ireturn))
          :catch ((s e h "java/lang/ArithmeticException")))
         (#x0009 "fmod" "()I" :stack 6 :locals 0
          :code ((iconst_5) (i2f) (iconst_3) (i2f) (frem) (ldc (:float #x41200000)) (fmul) (f2i)
                 (bipush -5) (i2d) (iconst_3) (i2d) (drem) (ldc2_w (:double #x4024000000000000)) (dmul) (d2i)
                 (bipush 100) (imul) (iadd) (ireturn)))
         (#x0009 "arr" "()I" :stack 4 :locals 3
          :code ((iconst_5) (newarray 10) (astore_0) (iconst_0) (istore_1)
                 fill (iload_1) (iconst_5) (if_icmpge sum) (aload_0) (iload_1) (iload_1) (iload_1) (imul) (iastore)
                 (iinc 1 1) (goto fill)
                 sum (iconst_0) (istore_2) (iconst_0) (istore_1)
                 next (iload_1) (aload_0) (arraylength) (if_icmpge done) (iload_2) (aload_0) (iload_1) (iaload) (iadd)
                 (istore_2) (iinc 1 1) (goto next)
                 done (iload_2) (ireturn)))
         (#x0009 "sub" "()I" :stack 1 :locals 2
          :code ((iconst_0) (istore_0) (jsr s) (iload_0) (ireturn)
                 s (astore_1) (iinc 0 7) (ret 1)))
         (#x0009 "main" "([Ljava/lang/String;)V" :stack 6 :locals 1
          :code ((getstatic (:field "java/lang/System" "out" "Ljava/io/PrintStream;")) (ldc (:string "xspe jvm"))
                 (invokevirtual (:method "java/io/PrintStream" "println" "(Ljava/lang/String;)V"))
                 ,@(print-int '(bipush 10) '(invokestatic (:method "JvmTest" "sum" "(I)I")))
                 ,@(print-long '(bipush 20) '(invokestatic (:method "JvmTest" "fact" "(I)J")))
                 ,@(print-int '(iconst_2) '(invokestatic (:method "JvmTest" "sw" "(I)I")))
                 ,@(print-int '(bipush 7) '(invokestatic (:method "JvmTest" "sw" "(I)I")))
                 ,@(print-int '(bipush -5) '(invokestatic (:method "JvmTest" "look" "(I)I")))
                 ,@(print-int '(iconst_3) '(invokestatic (:method "JvmTest" "look" "(I)I")))
                 ,@(print-int '(bipush 7) '(iconst_2) '(invokestatic (:method "JvmTest" "div" "(II)I")))
                 ,@(print-int '(iconst_1) '(iconst_0) '(invokestatic (:method "JvmTest" "div" "(II)I")))
                 ,@(print-int '(invokestatic (:method "JvmTest" "fmod" "()I")))
                 ,@(print-int '(ldc (:int #x80000000)) '(iconst_m1) '(idiv))
                 ,@(print-int '(fconst_0) '(fconst_0) '(fdiv) '(f2i))
                 ,@(print-long '(ldc (:float #x7149F2CA)) '(f2l))
                 ,@(print-int '(invokestatic (:method "JvmTest" "arr" "()I")))
                 ,@(print-int '(invokestatic (:method "JvmTest" "sub" "()I")))
                 ,@(print-int '(new (:class "JvmTest")) '(dup)
                              '(invokespecial (:method "JvmTest" "<init>" "()V"))
                              '(dup) '(bipush 42) '(putfield (:field "JvmTest" "v" "I"))
                              '(invokevirtual (:method "JvmTest" "get" "()I")))
                 ,@(print-int '(fconst_1) '(fconst_0) '(fconst_0) '(fdiv) '(fcmpg))
                 ,@(print-int '(sipush 200) '(i2b))
                 ,@(print-int '(iconst_1) '(bipush 33) '(ishl))
                 (iconst_5) (putstatic (:field "JvmTest" "count" "I"))
                 ,@(print-int '(getstatic (:field "JvmTest" "count" "I")))
                 (return))))))))
