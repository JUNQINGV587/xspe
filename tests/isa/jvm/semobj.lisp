;;;; semobj.lisp - the cases of sem.lisp for arrays, fields, invocation, objects, exceptions and monitors.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; On the records of fixture.lisp. By hand:
;;;;   invokestatic add(20, 22) returns 42 (#x2A), pc past the invoke (+07)
;;;;   new A, f = 77 by putfield, get() by invokevirtual through A's vtable: 77 (#x4D)
;;;;   ldc 123456 (#x1E240), ldc2_w #x100000002: slots 2 1
;;;;   ldc of the unresolved String: exc 11 (:unresolved), xarg 8, pc +0
;;;;   putstatic 1L to s, s + s: 2
;;;;   int[3], a[2] = 9, a[2]: 9; its length: 3
;;;;   int[1][5]: AIOOBE, an E, caught by main's handler at #x40 (55 = #x37)
;;;;   new int[-1]: a G, caught by the handler for E, its superclass (66 = #x42)
;;;;   athrow of a new E: caught (4)
;;;;   5 / 0: an F, which no handler takes: halt 2, xarg the F (the heap's first object)
;;;;   monitorenter twice and monitorexit twice: no exception; a monitorexit of a monitor
;;;;   not owned: exc 08 (IllegalMonitorStateException, no class in xcls: left pending)
;;;;   instanceof A of an A: 1, of null: 0; checkcast E of an A: exc 07
;;;;   invokestatic of the native nat: exc 12 (:native), xarg its record #x20880
;;;;   new int[2][3]: 2 and 3, the lengths
;;;;   bastore 3 into a boolean[]: 1 from Java SE 9 ([JVMS9] 6.5.bastore), 3 in jdk102
;;;;   deep() calling itself: StackOverflowError (exc 0A, left pending) at 9360
;;;;   frames: each takes 7 link slots, below the 65535 of frame-room-p

(in-package :isa.jvm)

(defcases
  ("invokestatic" 7 ((bipush 20) (bipush 22) (invokestatic 1)))
  ("invokevirtual" 8 ((new 3) (dup) (bipush 77) (putfield 2) (invokevirtual 4)))
  ("ldc" 2 ((ldc 5) (ldc2_w 6)))
  ("ldc unresolved" 1 ((ldc 8)))
  ("static long" 5 ((lconst_1) (putstatic 9) (getstatic 9) (getstatic 9) (ladd)))
  ("int array" 11 ((iconst_3) (newarray 10) (dup) (iconst_2) (bipush 9) (iastore) (iconst_2) (iaload)
                   (iconst_3) (newarray 10) (arraylength)))
  ("aioobe caught" 6 ((iconst_1) (newarray 10) (iconst_5) (iaload) (org #x40) (pop) (bipush 55)))
  ("negsize caught" 4 ((iconst_m1) (newarray 10) (org #x40) (pop) (bipush 66)))
  ("athrow caught" 4 ((new 10) (athrow) (org #x40) (pop) (iconst_4)))
  ("uncaught" 3 ((iconst_5) (iconst_0) (idiv)))
  ("monitors" 8 ((new 3) (dup) (monitorenter) (dup) (monitorenter) (dup) (monitorexit) (monitorexit)))
  ("monitor not owned" 2 ((new 3) (monitorexit)))
  ("instanceof checkcast" 6 ((new 3) (instanceof 3) (aconst_null) (instanceof 3) (new 3) (checkcast 10)))
  ("native" 1 ((invokestatic 13)))
  ("multianewarray" 9 ((iconst_2) (iconst_3) (multianewarray 11 2) (dup) (arraylength) (swap) (iconst_1) (aaload)
                       (arraylength)))
  ("bastore boolean" 8 ((iconst_2) (newarray 4) (dup) (iconst_0) (iconst_3) (bastore) (iconst_0) (baload)))
  ("stack overflow" 10000 ((invokestatic 12))))
