;;;; state.lisp - the JVM's state: frames of slots, the operand stack, pc, the described object model, exceptions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One thread of the Java Virtual Machine ([JVMS21] 2.5.1, 2.6): its frames
;;;; on one array of 32-bit slots, as the specification's local variables
;;;; and operand stacks are slots ([JVMS21] 2.6.1, 2.6.2):
;;;;
;;;;   slots    65536 slots; every index is taken modulo 65536, so a wrong
;;;;            index of unverified code stays in the array
;;;;   lp       the current frame's local variable 0 (a slot index)
;;;;   fl       the current frame's link: the 7 slots after its locals
;;;;            (FRAME-LINK below)
;;;;   sp       the operand stack's next free slot: the stack of the frame
;;;;            is fl + 7 .. sp - 1, its top at sp - 1
;;;;   depth    the frames below the current one (0: the outermost)
;;;;   pc npc   the instruction's address in guest memory and the next one's
;;;;   cb       the address of the current method's code[0]: tableswitch and
;;;;            lookupswitch align to it ([JVMS21] 6.5.tableswitch)
;;;;   cp       the current class's run-time constant pool (RCP below)
;;;;   mth      the current method's record (METHOD below)
;;;;   heap hend  the object heap's next free byte and its end (array.lisp)
;;;;   tid      the thread's id, nonzero: the owner a monitor records
;;;;   xcls     the class record of the Throwable the virtual machine
;;;;            itself throws for each exception code (+EXC-NULL+ ...), set
;;;;            by the runtime; 0 where none is loaded
;;;;   pcls     the class record of each primitive array class, by its atype
;;;;            code (4 .. 11), set by the runtime: the class a primitive
;;;;            array's klass word (its atype) stands for
;;;;   exc xarg the exception the last instruction raised, and its argument
;;;;   halt     +HALT-RUN+, or why the thread stopped
;;;;
;;;; A long or a double takes two slots, n and n + 1 ([JVMS21] 2.6.1: "the
;;;; value of type long or type double occupies two consecutive local
;;;; variables"; 2.6.2 for the operand stack). The specification leaves the
;;;; order of the halves to the implementation; the kit keeps the low word
;;;; in slot n and the high word in n + 1, on the stack and in the locals
;;;; alike (no instruction can see the difference: [JVMS21] 4.10.2.4
;;;; forbids reading half of one).
;;;;
;;;; The declarations are docs/norm.md's: DEFREGS (the slots as one file,
;;;; the GPR file (:role :gpr): in verified code an operand is at a fixed
;;;; offset from sp at each pc ([JVMS21] 4.10.1), so a pair's matcher can
;;;; give a stack slot a host register (the maintainer chose one flat file
;;;; with this role over a file per frame); lp, sp, fl and the others as
;;;; single registers), DEFCONTROL (variable
;;;; length: the step gives the length; branch offsets from the opcode's
;;;; address, :rel-base :pc [JVMS21] 6.5.goto "the address of the opcode of
;;;; this goto instruction"), DEFMEM (big-endian, the class file's order
;;;; [JVMS21] 4: the heap's byte order is the kit's choice, no instruction
;;;; sees it) and DEFEXCEPTIONS.
;;;;
;;;; THE OBJECT MODEL. The specification gives objects no layout ([JVMS21]
;;;; 2.7); the kit's is below, in guest memory. A reference is the address
;;;; of its object's header, null is 0 ([JVMS21] 2.4 leaves its value
;;;; open). The runtime (src/sys/jvm) builds the records when it loads and
;;;; links a class; the instructions read them. Every word is a u32.
;;;;
;;;;   object   +0 klass (a class record; a primitive array's is its atype
;;;;            code 4 .. 11) +4 the monitor's owner (a thread id, 0: free)
;;;;            +8 the monitor's entry count +12 an array's length; the
;;;;            fields, or the elements, from +16
;;;;   class    +0 super +4 the RCP +8 an instance's bytes, the header
;;;;            included +12 the vtable (method records) +16 its count +20
;;;;            the flags ([JVMS21] 4.1 ACC_*, and +CLASS-ARRAY-ROOT+) +24 an
;;;;            array class's component (a class record or an atype code)
;;;;            +28 every proper supertype (class records: classes and
;;;;            interfaces) +32 their count +36 the itable (pairs: an
;;;;            interface method's key, the method record) +40 its count
;;;;            +44 the java.lang.Class object (ldc of a Class) +48 the array
;;;;            class whose component this class is (anewarray), 0 until
;;;;            the runtime makes it
;;;;   method   +0 code[0]'s address +4 max_locals +8 max_stack +12 the
;;;;            arguments' slots (this included) +16 the flags ([JVMS21]
;;;;            4.6 ACC_*) +20 its class +24 its vtable index, or its key
;;;;            for an interface method +28 the exception table (entries of
;;;;            4 words: start_pc end_pc handler_pc and the catch type's
;;;;            class record, 0 for any [JVMS21] 4.7.3: the runtime resolves
;;;;            the catch types when it links the method) +32 its entries
;;;;            +36 the return kind (+RET-VOID+ ...) +40 the runtime's id of
;;;;            a native method. A vtable index of #xFFFFFFFF: the method
;;;;            is not in the vtable (private, or final in Object), and
;;;;            invokevirtual runs the resolved method
;;;;   field    +0 an instance field's offset from the object's address, or
;;;;            a static field's address +4 the descriptor's first
;;;;            character ([JVMS21] 4.3.2: B C D F I J S Z L [) +8 its class
;;;;   RCP      entry i at cp + 8 i: +0 its tag ([JVMS21] table 4.4-B) +4
;;;;            its value: an Integer's or Float's bits; a Long's or
;;;;            Double's high word, the low word in entry i + 1 (the two
;;;;            entries it takes [JVMS21] 4.4.5); a Fieldref's field
;;;;            record, a Methodref's method record, a Class's class
;;;;            record, a String's object: 0 until the runtime resolves it

(in-package :isa.jvm)

(defstruct (jvm (:conc-name jvm-) (:predicate jvm-state-p))
  (slots (make-array 65536 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (65536)))
  (lp 0 :type (unsigned-byte 16))
  (sp 0 :type (unsigned-byte 16))
  (fl 0 :type (unsigned-byte 16))
  (depth 0 :type (unsigned-byte 16))
  (pc 0 :type (unsigned-byte 32))
  (npc 0 :type (unsigned-byte 32))
  (cb 0 :type (unsigned-byte 32))
  (cp 0 :type (unsigned-byte 32))
  (mth 0 :type (unsigned-byte 32))
  (heap 0 :type (unsigned-byte 32))
  (hend 0 :type (unsigned-byte 32))
  (tid 1 :type (unsigned-byte 32))
  (xcls (make-array 32 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (32)))
  (pcls (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (16)))
  (exc 0 :type (unsigned-byte 8))
  (xarg 0 :type (unsigned-byte 32))
  (halt 0 :type (unsigned-byte 8)))

;;; halt
(defconstant +halt-run+ 0)
(defconstant +halt-return+ 1)           ; the outermost frame returned: its value at lp
(defconstant +halt-uncaught+ 2)         ; an exception no frame catches: the Throwable in xarg

;;; the exception codes (exc). The first are the virtual machine's own
;;; Throwables ([JVMS21] 2.10 and each instruction's "Run-time Exceptions"),
;;; xcls's index; then the stops the runtime takes over, xarg their argument.
(defconstant +exc-none+ 0)
(defconstant +exc-illegal+ 1)           ; not an instruction (a reserved or undefined opcode) [JVMS21] 6.2
(defconstant +exc-null+ 2)              ; java/lang/NullPointerException
(defconstant +exc-bound+ 3)             ; java/lang/ArrayIndexOutOfBoundsException
(defconstant +exc-arith+ 4)             ; java/lang/ArithmeticException (integer division by zero)
(defconstant +exc-negsize+ 5)           ; java/lang/NegativeArraySizeException
(defconstant +exc-store+ 6)             ; java/lang/ArrayStoreException
(defconstant +exc-cast+ 7)              ; java/lang/ClassCastException
(defconstant +exc-monitor+ 8)           ; java/lang/IllegalMonitorStateException
(defconstant +exc-oom+ 9)               ; java/lang/OutOfMemoryError
(defconstant +exc-overflow+ 10)         ; java/lang/StackOverflowError
(defconstant +exc-abstract+ 11)         ; java/lang/AbstractMethodError
(defconstant +exc-incompat+ 12)         ; java/lang/IncompatibleClassChangeError
(defconstant +exc-instantiation+ 13)    ; java/lang/InstantiationError (new of an interface or abstract class)
(defconstant +exc-throw+ 16)            ; athrow: xarg the Throwable
(defconstant +exc-unresolved+ 17)       ; xarg: the RCP index the runtime must resolve, then run the instruction again
(defconstant +exc-native+ 18)           ; xarg: a native method's record, which the runtime runs
(defconstant +exc-block+ 19)            ; xarg: an object whose monitor another thread owns (the scheduler's)
(defconstant +exc-refused+ 20)          ; xarg: what the kit cannot describe yet (+REFUSE-...+)

;;; what a +EXC-REFUSED+ names
(defconstant +refuse-no-heap+ 1)        ; the heap is full and no collector is described (no GC: a gap)
(defconstant +refuse-ldc-kind+ 2)       ; ldc2_w of a Dynamic constant (no bootstrap)
(defconstant +refuse-no-class+ 3)       ; a primitive array whose class (pcls) the runtime has not given
(defconstant +refuse-no-mirror+ 4)      ; a static synchronized method whose class has no java.lang.Class object yet

(defexceptions jvm :place (jvm-exc cpu) :record ((:address (jvm-xarg cpu) 32))
  :kinds ((:illegal +exc-illegal+) (:null-pointer +exc-null+) (:bound +exc-bound+)
          (:divide-error +exc-arith+) (:negative-size +exc-negsize+) (:array-store +exc-store+)
          (:class-cast +exc-cast+) (:monitor-state +exc-monitor+) (:out-of-memory +exc-oom+)
          (:stack-overflow +exc-overflow+) (:abstract-method +exc-abstract+)
          (:incompatible-class +exc-incompat+) (:instantiation +exc-instantiation+)
          (:throw +exc-throw+) (:unresolved +exc-unresolved+)
          (:native +exc-native+) (:monitor-block +exc-block+) (:refused +exc-refused+)))

(defregs jvm
  (slot :count 65536 :width 32 :role :gpr :slot jvm-slots
        :doc "the frames' local variables, links and operand stacks")
  (lp :width 16 :slot jvm-lp :doc "the current frame's local 0")
  (sp :width 16 :slot jvm-sp :doc "the operand stack's next free slot")
  (fl :width 16 :slot jvm-fl :doc "the current frame's link")
  (depth :width 16 :slot jvm-depth)
  (cb :width 32 :slot jvm-cb :doc "the current method's code[0]")
  (cp :width 32 :slot jvm-cp :doc "the current class's run-time constant pool")
  (mth :width 32 :slot jvm-mth :doc "the current method's record")
  (heap :width 32 :slot jvm-heap)
  (hend :width 32 :slot jvm-hend)
  (tid :width 32 :slot jvm-tid))

(defcontrol jvm :pc (jvm-pc cpu) :npc (jvm-npc cpu) :addr-width 32 :insn-bytes :variable :rel-base :pc)

(defmem jvm :order :be :addr-width 32)

;;; the object model's offsets (the header comment)
(defconstant +obj-klass+ 0)
(defconstant +obj-owner+ 4)
(defconstant +obj-count+ 8)
(defconstant +obj-length+ 12)
(defconstant +obj-header+ 16)

(defconstant +class-super+ 0)
(defconstant +class-rcp+ 4)
(defconstant +class-size+ 8)
(defconstant +class-vtable+ 12)
(defconstant +class-nvtable+ 16)
(defconstant +class-flags+ 20)
(defconstant +class-elem+ 24)
(defconstant +class-supers+ 28)
(defconstant +class-nsupers+ 32)
(defconstant +class-itable+ 36)
(defconstant +class-nitable+ 40)
(defconstant +class-mirror+ 44)
(defconstant +class-arrayof+ 48)       ; the array class of this component, 0 until the runtime makes it
(defconstant +class-record+ 52)        ; a class record's bytes

(defconstant +method-code+ 0)
(defconstant +method-locals+ 4)
(defconstant +method-stack+ 8)
(defconstant +method-args+ 12)
(defconstant +method-flags+ 16)
(defconstant +method-class+ 20)
(defconstant +method-index+ 24)
(defconstant +method-xtab+ 28)
(defconstant +method-nxtab+ 32)
(defconstant +method-ret+ 36)
(defconstant +method-native+ 40)
(defconstant +method-record+ 44)       ; a method record's bytes

(defconstant +field-where+ 0)
(defconstant +field-kind+ 4)
(defconstant +field-class+ 8)
(defconstant +field-record+ 12)

;;; access flags [JVMS21] 4.1 table 4.1-B, 4.6 table 4.6-A
(defconstant +acc-static+ #x0008)
(defconstant +acc-synchronized+ #x0020)
(defconstant +acc-super+ #x0020)
(defconstant +acc-native+ #x0100)
(defconstant +acc-interface+ #x0200)
(defconstant +acc-abstract+ #x0400)
;; the kit's: a class every array is assignable to (Object, Cloneable,
;; java.io.Serializable [JVMS21] 6.5.checkcast)
(defconstant +class-array-root+ #x10000)

;;; a method's return kind (+method-ret+): what ireturn narrows to
;;; ([JVMS21] 6.5.ireturn) and the slots of the value
(defconstant +ret-void+ 0)
(defconstant +ret-int+ 1)
(defconstant +ret-wide+ 2)              ; long, double: two slots
(defconstant +ret-boolean+ 3)
(defconstant +ret-byte+ 4)
(defconstant +ret-char+ 5)
(defconstant +ret-short+ 6)
(defconstant +ret-one+ 7)               ; float, a reference: one slot as it is

;;; the frame link: 7 slots at fl
(defconstant +link-pc+ 0)               ; the caller's invoke instruction
(defconstant +link-lp+ 1)
(defconstant +link-fl+ 2)
(defconstant +link-cb+ 3)
(defconstant +link-cp+ 4)
(defconstant +link-mth+ 5)
(defconstant +link-lock+ 6)             ; the object a synchronized method locked, or 0
(defconstant +link-slots+ 7)

;;; the constant pool tags [JVMS21] table 4.4-B
(defconstant +cp-utf8+ 1)
(defconstant +cp-integer+ 3)
(defconstant +cp-float+ 4)
(defconstant +cp-long+ 5)
(defconstant +cp-double+ 6)
(defconstant +cp-class+ 7)
(defconstant +cp-string+ 8)
(defconstant +cp-fieldref+ 9)
(defconstant +cp-methodref+ 10)
(defconstant +cp-imethodref+ 11)
(defconstant +cp-nametype+ 12)
(defconstant +cp-mhandle+ 15)
(defconstant +cp-mtype+ 16)
(defconstant +cp-dynamic+ 17)
(defconstant +cp-indy+ 18)
(defconstant +cp-module+ 19)
(defconstant +cp-package+ 20)

;;; the array type codes of newarray [JVMS21] table 6.5.newarray-A
(defconstant +t-boolean+ 4)
(defconstant +t-char+ 5)
(defconstant +t-float+ 6)
(defconstant +t-double+ 7)
(defconstant +t-byte+ 8)
(defconstant +t-short+ 9)
(defconstant +t-int+ 10)
(defconstant +t-long+ 11)
