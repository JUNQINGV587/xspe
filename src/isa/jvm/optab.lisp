;;;; optab.lisp - the JVM's opcode table: every standard opcode, its operands and its stack effect, from [JVMS21].
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Written by hand as data from [JVMS21] chapter 6 (each instruction's
;;;; "Format", "Forms" and "Operand Stack") and chapter 7 ("Opcode
;;;; Mnemonics by Opcode"); there is no machine-readable table to generate
;;;; it from. The mnemonics and opcodes were checked against chapter 7 of
;;;; the HTML edition (jvms-7.html, SHA-256 in docs/refs.md [JVMS21]): the
;;;; 202 standard opcodes and the 3 reserved ones (breakpoint, impdep1,
;;;; impdep2, [JVMS21] 6.2), which no class file may hold and which the
;;;; decoder leaves undefined. Each row is
;;;;
;;;;   (opcode mnemonic operands pops pushes)
;;;;
;;;; OPERANDS: the bytes after the opcode, in order, each (name bits kind):
;;;;   :cp      an index into the run-time constant pool (unsigned)
;;;;   :local   a local variable index (unsigned)
;;;;   :imm     a signed immediate (bipush, sipush, iinc's const)
;;;;   :branch  a signed branch offset from the opcode's address
;;;;   :count   invokeinterface's count, multianewarray's dimensions (unsigned)
;;;;   :atype   newarray's array type code ([JVMS21] table 6.5.newarray-A)
;;;;   :zero    a byte that must be zero (invokeinterface's fourth,
;;;;            invokedynamic's third and fourth): a static constraint
;;;;            ([JVMS21] 4.9.1) that the verifier checks; the decoder does
;;;;            not read it
;;;; Multi-byte operands are big-endian: "(byte1 << 8) | byte2" [JVMS21] 6.5.
;;;;
;;;; POPS and PUSHES: the operand stack before and after, the deepest
;;;; value first, as [JVMS21] writes "..., value1, value2 -> ..., result".
;;;; A value's kind gives its slots ([JVMS21] 2.6.2: long and double are
;;;; category 2, two slots; the others one):
;;;;   :i int   :f float   :a reference   :r returnAddress    one slot
;;;;   :l long  :d double                                    two slots
;;;;   :s one slot of any kind (pop, dup, swap: they move slots, not values)
;;;;   :var  the effect depends on a descriptor in the constant pool or on
;;;;         the instruction (invoke*, the field accesses, multianewarray,
;;;;         ldc), on the switch tables, or ends the frame (the returns);
;;;;         the body states it (object.lisp, flow.lisp)
;;;; The stack effect is data for the matcher: at a verified instruction the
;;;; operand stack's depth is a constant ([JVMS21] 4.10.1, 4.10.2.2), so a
;;;; slot at depth k is a register of that pc.
;;;;
;;;; The instruction word (state.lisp) is the opcode and the five bytes
;;;; after it, big-endian: 48 bits, the longest fixed instruction being
;;;; wide iinc (6 bytes). tableswitch and lookupswitch are variable: their
;;;; padding and tables are read from the code (flow.lisp).

(in-package :isa.jvm)

(eval-when (:compile-toplevel :load-toplevel :execute)

  (defparameter *jvm-optab*
    '(;; constants [JVMS21] 6.5
      (#x00 nop () () ())
      (#x01 aconst_null () () (:a))
      (#x02 iconst_m1 () () (:i))
      (#x03 iconst_0 () () (:i))
      (#x04 iconst_1 () () (:i))
      (#x05 iconst_2 () () (:i))
      (#x06 iconst_3 () () (:i))
      (#x07 iconst_4 () () (:i))
      (#x08 iconst_5 () () (:i))
      (#x09 lconst_0 () () (:l))
      (#x0a lconst_1 () () (:l))
      (#x0b fconst_0 () () (:f))
      (#x0c fconst_1 () () (:f))
      (#x0d fconst_2 () () (:f))
      (#x0e dconst_0 () () (:d))
      (#x0f dconst_1 () () (:d))
      (#x10 bipush ((value 8 :imm)) () (:i))
      (#x11 sipush ((value 16 :imm)) () (:i))
      (#x12 ldc ((index 8 :cp)) () :var)
      (#x13 ldc_w ((index 16 :cp)) () :var)
      (#x14 ldc2_w ((index 16 :cp)) () :var)
      ;; loads
      (#x15 iload ((index 8 :local)) () (:i))
      (#x16 lload ((index 8 :local)) () (:l))
      (#x17 fload ((index 8 :local)) () (:f))
      (#x18 dload ((index 8 :local)) () (:d))
      (#x19 aload ((index 8 :local)) () (:a))
      (#x1a iload_0 () () (:i))
      (#x1b iload_1 () () (:i))
      (#x1c iload_2 () () (:i))
      (#x1d iload_3 () () (:i))
      (#x1e lload_0 () () (:l))
      (#x1f lload_1 () () (:l))
      (#x20 lload_2 () () (:l))
      (#x21 lload_3 () () (:l))
      (#x22 fload_0 () () (:f))
      (#x23 fload_1 () () (:f))
      (#x24 fload_2 () () (:f))
      (#x25 fload_3 () () (:f))
      (#x26 dload_0 () () (:d))
      (#x27 dload_1 () () (:d))
      (#x28 dload_2 () () (:d))
      (#x29 dload_3 () () (:d))
      (#x2a aload_0 () () (:a))
      (#x2b aload_1 () () (:a))
      (#x2c aload_2 () () (:a))
      (#x2d aload_3 () () (:a))
      (#x2e iaload () (:a :i) (:i))
      (#x2f laload () (:a :i) (:l))
      (#x30 faload () (:a :i) (:f))
      (#x31 daload () (:a :i) (:d))
      (#x32 aaload () (:a :i) (:a))
      (#x33 baload () (:a :i) (:i))
      (#x34 caload () (:a :i) (:i))
      (#x35 saload () (:a :i) (:i))
      ;; stores
      (#x36 istore ((index 8 :local)) (:i) ())
      (#x37 lstore ((index 8 :local)) (:l) ())
      (#x38 fstore ((index 8 :local)) (:f) ())
      (#x39 dstore ((index 8 :local)) (:d) ())
      (#x3a astore ((index 8 :local)) (:a) ())     ; also a returnAddress [JVMS21] 6.5.astore
      (#x3b istore_0 () (:i) ())
      (#x3c istore_1 () (:i) ())
      (#x3d istore_2 () (:i) ())
      (#x3e istore_3 () (:i) ())
      (#x3f lstore_0 () (:l) ())
      (#x40 lstore_1 () (:l) ())
      (#x41 lstore_2 () (:l) ())
      (#x42 lstore_3 () (:l) ())
      (#x43 fstore_0 () (:f) ())
      (#x44 fstore_1 () (:f) ())
      (#x45 fstore_2 () (:f) ())
      (#x46 fstore_3 () (:f) ())
      (#x47 dstore_0 () (:d) ())
      (#x48 dstore_1 () (:d) ())
      (#x49 dstore_2 () (:d) ())
      (#x4a dstore_3 () (:d) ())
      (#x4b astore_0 () (:a) ())
      (#x4c astore_1 () (:a) ())
      (#x4d astore_2 () (:a) ())
      (#x4e astore_3 () (:a) ())
      (#x4f iastore () (:a :i :i) ())
      (#x50 lastore () (:a :i :l) ())
      (#x51 fastore () (:a :i :f) ())
      (#x52 dastore () (:a :i :d) ())
      (#x53 aastore () (:a :i :a) ())
      (#x54 bastore () (:a :i :i) ())
      (#x55 castore () (:a :i :i) ())
      (#x56 sastore () (:a :i :i) ())
      ;; stack: slots, whatever their kind [JVMS21] 6.5.pop .. swap; the
      ;; forms by category ("Form 1", "Form 2") are one effect on slots
      (#x57 pop () (:s) ())
      (#x58 pop2 () (:s :s) ())
      (#x59 dup () (:s) (:s :s))
      (#x5a dup_x1 () (:s :s) (:s :s :s))
      (#x5b dup_x2 () (:s :s :s) (:s :s :s :s))
      (#x5c dup2 () (:s :s) (:s :s :s :s))
      (#x5d dup2_x1 () (:s :s :s) (:s :s :s :s :s))
      (#x5e dup2_x2 () (:s :s :s :s) (:s :s :s :s :s :s))
      (#x5f swap () (:s :s) (:s :s))
      ;; arithmetic
      (#x60 iadd () (:i :i) (:i))
      (#x61 ladd () (:l :l) (:l))
      (#x62 fadd () (:f :f) (:f))
      (#x63 dadd () (:d :d) (:d))
      (#x64 isub () (:i :i) (:i))
      (#x65 lsub () (:l :l) (:l))
      (#x66 fsub () (:f :f) (:f))
      (#x67 dsub () (:d :d) (:d))
      (#x68 imul () (:i :i) (:i))
      (#x69 lmul () (:l :l) (:l))
      (#x6a fmul () (:f :f) (:f))
      (#x6b dmul () (:d :d) (:d))
      (#x6c idiv () (:i :i) (:i))
      (#x6d ldiv () (:l :l) (:l))
      (#x6e fdiv () (:f :f) (:f))
      (#x6f ddiv () (:d :d) (:d))
      (#x70 irem () (:i :i) (:i))
      (#x71 lrem () (:l :l) (:l))
      (#x72 frem () (:f :f) (:f))
      (#x73 drem () (:d :d) (:d))
      (#x74 ineg () (:i) (:i))
      (#x75 lneg () (:l) (:l))
      (#x76 fneg () (:f) (:f))
      (#x77 dneg () (:d) (:d))
      (#x78 ishl () (:i :i) (:i))
      (#x79 lshl () (:l :i) (:l))
      (#x7a ishr () (:i :i) (:i))
      (#x7b lshr () (:l :i) (:l))
      (#x7c iushr () (:i :i) (:i))
      (#x7d lushr () (:l :i) (:l))
      (#x7e iand () (:i :i) (:i))
      (#x7f land () (:l :l) (:l))
      (#x80 ior () (:i :i) (:i))
      (#x81 lor () (:l :l) (:l))
      (#x82 ixor () (:i :i) (:i))
      (#x83 lxor () (:l :l) (:l))
      (#x84 iinc ((index 8 :local) (const 8 :imm)) () ())
      ;; conversions
      (#x85 i2l () (:i) (:l))
      (#x86 i2f () (:i) (:f))
      (#x87 i2d () (:i) (:d))
      (#x88 l2i () (:l) (:i))
      (#x89 l2f () (:l) (:f))
      (#x8a l2d () (:l) (:d))
      (#x8b f2i () (:f) (:i))
      (#x8c f2l () (:f) (:l))
      (#x8d f2d () (:f) (:d))
      (#x8e d2i () (:d) (:i))
      (#x8f d2l () (:d) (:l))
      (#x90 d2f () (:d) (:f))
      (#x91 i2b () (:i) (:i))
      (#x92 i2c () (:i) (:i))
      (#x93 i2s () (:i) (:i))
      ;; comparisons
      (#x94 lcmp () (:l :l) (:i))
      (#x95 fcmpl () (:f :f) (:i))
      (#x96 fcmpg () (:f :f) (:i))
      (#x97 dcmpl () (:d :d) (:i))
      (#x98 dcmpg () (:d :d) (:i))
      (#x99 ifeq ((offset 16 :branch)) (:i) ())
      (#x9a ifne ((offset 16 :branch)) (:i) ())
      (#x9b iflt ((offset 16 :branch)) (:i) ())
      (#x9c ifge ((offset 16 :branch)) (:i) ())
      (#x9d ifgt ((offset 16 :branch)) (:i) ())
      (#x9e ifle ((offset 16 :branch)) (:i) ())
      (#x9f if_icmpeq ((offset 16 :branch)) (:i :i) ())
      (#xa0 if_icmpne ((offset 16 :branch)) (:i :i) ())
      (#xa1 if_icmplt ((offset 16 :branch)) (:i :i) ())
      (#xa2 if_icmpge ((offset 16 :branch)) (:i :i) ())
      (#xa3 if_icmpgt ((offset 16 :branch)) (:i :i) ())
      (#xa4 if_icmple ((offset 16 :branch)) (:i :i) ())
      (#xa5 if_acmpeq ((offset 16 :branch)) (:a :a) ())
      (#xa6 if_acmpne ((offset 16 :branch)) (:a :a) ())
      ;; control
      (#xa7 goto ((offset 16 :branch)) () ())
      (#xa8 jsr ((offset 16 :branch)) () (:r))
      (#xa9 ret ((index 8 :local)) () ())
      (#xaa tableswitch () (:i) ())
      (#xab lookupswitch () (:i) ())
      (#xac ireturn () (:i) :var)
      (#xad lreturn () (:l) :var)
      (#xae freturn () (:f) :var)
      (#xaf dreturn () (:d) :var)
      (#xb0 areturn () (:a) :var)
      (#xb1 return () () :var)
      ;; references
      (#xb2 getstatic ((index 16 :cp)) () :var)
      (#xb3 putstatic ((index 16 :cp)) :var ())
      (#xb4 getfield ((index 16 :cp)) (:a) :var)
      (#xb5 putfield ((index 16 :cp)) :var ())
      (#xb6 invokevirtual ((index 16 :cp)) :var :var)
      (#xb7 invokespecial ((index 16 :cp)) :var :var)
      (#xb8 invokestatic ((index 16 :cp)) :var :var)
      (#xb9 invokeinterface ((index 16 :cp) (count 8 :count) (pad 8 :zero)) :var :var)
      (#xba invokedynamic ((index 16 :cp) (pad 16 :zero)) :var :var)
      (#xbb new ((index 16 :cp)) () (:a))
      (#xbc newarray ((atype 8 :atype)) (:i) (:a))
      (#xbd anewarray ((index 16 :cp)) (:i) (:a))
      (#xbe arraylength () (:a) (:i))
      (#xbf athrow () (:a) :var)
      (#xc0 checkcast ((index 16 :cp)) (:a) (:a))
      (#xc1 instanceof ((index 16 :cp)) (:a) (:i))
      (#xc2 monitorenter () (:a) ())
      (#xc3 monitorexit () (:a) ())
      ;; extended: wide is *JVM-WIDE-OPTAB*'s rows
      (#xc5 multianewarray ((index 16 :cp) (dims 8 :count)) :var (:a))
      (#xc6 ifnull ((offset 16 :branch)) (:a) ())
      (#xc7 ifnonnull ((offset 16 :branch)) (:a) ())
      (#xc8 goto_w ((offset 32 :branch)) () ())
      (#xc9 jsr_w ((offset 32 :branch)) () (:r)))
    "the standard opcodes but wide, [JVMS21] chapters 6 and 7")

  ;; wide (#xC4) and the instruction it modifies [JVMS21] 6.5.wide: format 1
  ;; for the loads, the stores and ret (a 16-bit index), format 2 for iinc
  ;; (a 16-bit index and a 16-bit signed constant)
  (defparameter *jvm-wide-optab*
    '((#x15 iload ((index 16 :local)) () (:i))
      (#x16 lload ((index 16 :local)) () (:l))
      (#x17 fload ((index 16 :local)) () (:f))
      (#x18 dload ((index 16 :local)) () (:d))
      (#x19 aload ((index 16 :local)) () (:a))
      (#x36 istore ((index 16 :local)) (:i) ())
      (#x37 lstore ((index 16 :local)) (:l) ())
      (#x38 fstore ((index 16 :local)) (:f) ())
      (#x39 dstore ((index 16 :local)) (:d) ())
      (#x3a astore ((index 16 :local)) (:a) ())
      (#xa9 ret ((index 16 :local)) () ())
      (#x84 iinc ((index 16 :local) (const 16 :imm)) () ()))
    "the instructions WIDE modifies, by the opcode after it")

  ;; [JVMS21] 6.2: reserved, never in a class file
  (defparameter *jvm-reserved-opcodes* '((#xca breakpoint) (#xfe impdep1) (#xff impdep2)))

  (defstruct (jvm-op (:conc-name jvm-op-))
    opcode mnemonic operands pops pushes wide)

  (defvar *jvm-ops* nil "every row as a JVM-OP, the wide forms after the others")

  (defun jvm-optab ()
    (or *jvm-ops*
        (setq *jvm-ops*
              (append (mapcar (lambda (r) (make-jvm-op :opcode (first r) :mnemonic (second r) :operands (third r)
                                                       :pops (fourth r) :pushes (fifth r)))
                              *jvm-optab*)
                      (mapcar (lambda (r) (make-jvm-op :opcode (first r) :mnemonic (second r) :operands (third r)
                                                       :pops (fourth r) :pushes (fifth r) :wide t))
                              *jvm-wide-optab*)))))

  (defun jvm-wide-optab () (remove-if-not #'jvm-op-wide (jvm-optab)))
  (defun jvm-reserved-opcodes () *jvm-reserved-opcodes*)

  (defun jvm-op (mnemonic &optional wide)
    "the row of MNEMONIC (a symbol or string), its wide form when WIDE"
    (or (find-if (lambda (o) (and (string-equal (symbol-name (jvm-op-mnemonic o)) (string mnemonic))
                                  (eq (and (jvm-op-wide o) t) (and wide t))))
                 (jvm-optab))
        (error "the JVM has no~:[~; wide~] ~A" wide mnemonic)))

  (defun jvm-op-name (o)
    "the instruction's DEFINSN name: the mnemonic, WIDE-<mnemonic> for a wide form"
    (if (jvm-op-wide o)
        (intern (concatenate 'string "WIDE-" (symbol-name (jvm-op-mnemonic o))) :isa.jvm)
        (jvm-op-mnemonic o)))

  (defun jvm-op-length (o)
    "the bytes of O's instruction, its opcode (and wide's) included; 1 for
     the switches, whose length the code gives"
    (+ (if (jvm-op-wide o) 2 1) (/ (reduce #'+ (mapcar #'second (jvm-op-operands o))) 8)))

  (defun jvm-slot-count (kinds)
    "the slots the values KINDS take ([JVMS21] 2.6.2); nil for :var"
    (if (eq kinds :var) nil
        (reduce #'+ (mapcar (lambda (k) (if (member k '(:l :d)) 2 1)) kinds))))

  (defun jvm-stack-effect (o)
    "O's change of the operand stack's depth in slots, or nil when the
     constant pool or the frame decides it"
    (let ((p (jvm-slot-count (jvm-op-pops o))) (q (jvm-slot-count (jvm-op-pushes o))))
      (and p q (- q p)))))
