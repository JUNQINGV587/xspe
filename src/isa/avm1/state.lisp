;;;; state.lisp - AVM1 virtual machine state, tagged values, guest heap object model, exceptions.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ActionScript 1/2 [SWF19] chapters 4 and 5:
;;;;
;;;;   tags, vals    65536-entry tagged operand stack (sp: next free slot)
;;;;   rtags, rvals  256 tagged registers (ActionStoreRegister, ActionDefineFunction2)
;;;;   frames        call frame stack (ret-pc, ret-cend, ret-cp, ret-cplen, ret-rbase)
;;;;   pc, npc       current and next ActionRecord guest byte addresses
;;;;   cb, cend      start and end of current action block (code[0] .. end)
;;;;   cp, cplen     ActionConstantPool table of u32 string record pointers
;;;;   globals       guest object record for global variables (_root / _global)
;;;;   swfver        SWF file version (3..43; governs versioned AVM1 rules)
;;;;   heap, hend    bump-allocated guest heap for strings, objects, arrays, functions
;;;;   exc, xarg     pending exception/stop code and argument
;;;;   halt          +HALT-RUN+, +HALT-RETURN+, or +HALT-END+
;;;;
;;;; Tagged values:
;;;;   +t-undef+ (0)  undefined
;;;;   +t-null+  (1)  null
;;;;   +t-bool+  (2)  boolean (val = 0 or 1)
;;;;   +t-num+   (3)  IEEE 754 binary64 bit pattern (val = u64 bits)
;;;;   +t-str+   (4)  guest addr of string record (+0 len u32, +4 bytes...)
;;;;   +t-obj+   (5)  guest addr of object record
;;;;   +t-arr+   (6)  guest addr of array object record
;;;;   +t-fn+    (7)  guest addr of function record
;;;;   +t-int+   (8)  signed 32-bit integer in low 32 bits of val (ActionPush int32)

(in-package :isa.avm1)

(defstruct (avm1 (:conc-name avm1-) (:predicate avm1-state-p))
  (tags (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (65536)))
  (vals (make-array 65536 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (65536)))
  (rtags (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0)
   :type (simple-array (unsigned-byte 8) (256)))
  (rvals (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0)
   :type (simple-array (unsigned-byte 64) (256)))
  (fpc (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (fcend (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (fcp (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (fcplen (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0)
   :type (simple-array (unsigned-byte 32) (256)))
  (sp 0 :type (unsigned-byte 16))
  (depth 0 :type (unsigned-byte 16))
  (pc 0 :type (unsigned-byte 32))
  (npc 0 :type (unsigned-byte 32))
  (cb 0 :type (unsigned-byte 32))
  (cend 0 :type (unsigned-byte 32))
  (cp 0 :type (unsigned-byte 32))
  (cplen 0 :type (unsigned-byte 32))
  (globals 0 :type (unsigned-byte 32))
  (swfver 8 :type (unsigned-byte 8))
  (heap 0 :type (unsigned-byte 32))
  (hend 0 :type (unsigned-byte 32))
  (exc 0 :type (unsigned-byte 8))
  (xarg 0 :type (unsigned-byte 32))
  (halt 0 :type (unsigned-byte 8)))

;;; halt codes
(defconstant +halt-run+ 0)
(defconstant +halt-return+ 1)
(defconstant +halt-end+ 2)

;;; exception codes
(defconstant +exc-none+ 0)
(defconstant +exc-illegal+ 1)
(defconstant +exc-unresolved+ 2)
(defconstant +exc-native+ 3)
(defconstant +exc-throw+ 4)
(defconstant +exc-refused+ 5)

;;; value tags
(defconstant +t-undef+ 0)
(defconstant +t-null+ 1)
(defconstant +t-bool+ 2)
(defconstant +t-num+ 3)
(defconstant +t-str+ 4)
(defconstant +t-obj+ 5)
(defconstant +t-arr+ 6)
(defconstant +t-fn+ 7)
(defconstant +t-int+ 8)

;;; native call kinds (xarg for +exc-native+)
(defconstant +nat-trace+ 1)
(defconstant +nat-timeline+ 2)
(defconstant +nat-prop+ 3)
(defconstant +nat-time+ 4)
(defconstant +nat-url+ 5)
(defconstant +nat-sprite+ 6)

;;; string record (+0 len u32, +4 bytes...)
(defconstant +str-len+ 0)
(defconstant +str-data+ 4)
(defconstant +str-header+ 4)

;;; object record (+0 proto u32, +4 count u32, +8 cap u32, +12 entries u32)
(defconstant +obj-proto+ 0)
(defconstant +obj-count+ 4)
(defconstant +obj-cap+ 8)
(defconstant +obj-entries+ 12)
(defconstant +obj-header+ 16)

;;; property entry (16 bytes: +0 key-str-ea u32, +4 tag u32, +8 val u64)
(defconstant +ent-key+ 0)
(defconstant +ent-tag+ 4)
(defconstant +ent-val+ 8)
(defconstant +ent-size+ 16)

;;; function record
(defconstant +fn-code+ 0)
(defconstant +fn-len+ 4)
(defconstant +fn-flags+ 8)
(defconstant +fn-nargs+ 12)
(defconstant +fn-nregs+ 16)
(defconstant +fn-params+ 20)
(defconstant +fn-header+ 24)

(defisa avm1 :width 8 :endian :little :state avm1
  :doc "ActionScript 1/2 bytecode (AVM1, SWF 3..8+)")

(defexceptions avm1 :place (avm1-exc cpu) :record ((:address (avm1-xarg cpu) 32))
  :kinds ((:illegal +exc-illegal+) (:unresolved +exc-unresolved+)
          (:native +exc-native+) (:throw +exc-throw+) (:refused +exc-refused+)))

(defregs avm1
  (val :count 65536 :width 64 :role :gpr :slot avm1-vals :doc "operand stack values")
  (tag :count 65536 :width 8 :slot avm1-tags :doc "operand stack tags")
  (rval :count 256 :width 64 :slot avm1-rvals :doc "register values")
  (rtag :count 256 :width 8 :slot avm1-rtags :doc "register tags")
  (sp :width 16 :slot avm1-sp)
  (depth :width 16 :slot avm1-depth)
  (cb :width 32 :slot avm1-cb)
  (cend :width 32 :slot avm1-cend)
  (cp :width 32 :slot avm1-cp)
  (cplen :width 32 :slot avm1-cplen)
  (globals :width 32 :slot avm1-globals)
  (heap :width 32 :slot avm1-heap)
  (hend :width 32 :slot avm1-hend))

(defcontrol avm1 :pc (avm1-pc cpu) :npc (avm1-npc cpu) :addr-width 32 :insn-bytes :variable :rel-base :npc)

(defmem avm1 :order :le :addr-width 32)

;;; stack, heap and coercion helpers (inside WITH-ISA (AVM1))

(defun avm1-alloc (cpu bytes)
  (declare (type avm1 cpu) (type (unsigned-byte 32) bytes))
  (let ((a (avm1-heap cpu))
        (n (wrap 32 (logand (+ bytes 7) #xFFFFFFF8))))
    (declare (type (unsigned-byte 32) a n))
    (if (> (+ a n) (avm1-hend cpu))
        0
        (progn
          (setf (avm1-heap cpu) (wrap 32 (+ a n)))
          (let ((i 0))
            (declare (type (unsigned-byte 32) i))
            (loop (when (>= i n) (return))
                  (with-isa (avm1) (set-mem 8 (+ a i) 0))
                  (setq i (+ i 1))))
          a))))

(defun avm1-make-str (cpu src len)
  "allocate a string record copying LEN bytes from guest SRC, or 0 if out of heap"
  (declare (type avm1 cpu) (type (unsigned-byte 32) src len))
  (let ((s (avm1-alloc cpu (wrap 32 (+ +str-header+ len 1)))))
    (declare (type (unsigned-byte 32) s))
    (when (/= s 0)
      (with-isa (avm1)
        (set-mem 32 (+ s +str-len+) len)
        (let ((i 0))
          (declare (type (unsigned-byte 32) i))
          (loop (when (>= i len) (return))
                (set-mem 8 (+ s +str-data+ i) (mem 8 (+ src i)))
                (setq i (+ i 1))))
        (set-mem 8 (+ s +str-data+ len) 0)))
    s))

(defun avm1-str-eq (a b)
  "1 if string records A and B have identical bytes, else 0"
  (declare (type (unsigned-byte 32) a b))
  (when (= a b) (return-from avm1-str-eq 1))
  (when (or (= a 0) (= b 0)) (return-from avm1-str-eq 0))
  (with-isa (avm1)
    (let ((la (mem 32 (+ a +str-len+)))
          (lb (mem 32 (+ b +str-len+))))
      (declare (type (unsigned-byte 32) la lb))
      (unless (= la lb) (return-from avm1-str-eq 0))
      (let ((i 0))
        (declare (type (unsigned-byte 32) i))
        (loop (when (>= i la) (return 1))
              (unless (= (mem 8 (+ a +str-data+ i)) (mem 8 (+ b +str-data+ i)))
                (return 0))
              (setq i (+ i 1)))))))

(defun avm1-make-obj (cpu cap)
  "allocate an object record with capacity CAP entries, or 0 if out of heap"
  (declare (type avm1 cpu) (type (unsigned-byte 32) cap))
  (let* ((c (if (< cap 8) 8 cap))
         (o (avm1-alloc cpu +obj-header+))
         (e (avm1-alloc cpu (wrap 32 (* c +ent-size+)))))
    (declare (type (unsigned-byte 32) c o e))
    (if (or (= o 0) (= e 0))
        0
        (with-isa (avm1)
          (set-mem 32 (+ o +obj-proto+) 0)
          (set-mem 32 (+ o +obj-count+) 0)
          (set-mem 32 (+ o +obj-cap+) c)
          (set-mem 32 (+ o +obj-entries+) e)
          o))))

(defun avm1-obj-find (obj key-str)
  "index of entry matching KEY-STR in OBJ, or #xFFFFFFFF"
  (declare (type (unsigned-byte 32) obj key-str))
  (when (= obj 0) (return-from avm1-obj-find #xFFFFFFFF))
  (with-isa (avm1)
    (let ((cnt (mem 32 (+ obj +obj-count+)))
          (ents (mem 32 (+ obj +obj-entries+)))
          (i 0))
      (declare (type (unsigned-byte 32) cnt ents i))
      (loop (when (>= i cnt) (return #xFFFFFFFF))
            (when (= (avm1-str-eq (mem 32 (+ ents (* i +ent-size+) +ent-key+)) key-str) 1)
              (return i))
            (setq i (+ i 1))))))

(declaim (type (unsigned-byte 8) *avm1-res-tag*) (type (unsigned-byte 64) *avm1-res-val*))
(defparameter *avm1-res-tag* 0)
(defparameter *avm1-res-val* 0)

(defun avm1-obj-get (obj key-str)
  "return 1 if KEY-STR is found on OBJ (setting *AVM1-RES-TAG* and *AVM1-RES-VAL*), else 0"
  (declare (type (unsigned-byte 32) obj key-str))
  (let ((idx (avm1-obj-find obj key-str)))
    (declare (type (unsigned-byte 32) idx))
    (if (= idx #xFFFFFFFF)
        (progn (setq *avm1-res-tag* +t-undef+ *avm1-res-val* 0) 0)
        (with-isa (avm1)
          (let ((e (+ (mem 32 (+ obj +obj-entries+)) (* idx +ent-size+))))
            (setq *avm1-res-tag* (wrap 8 (mem 32 (+ e +ent-tag+)))
                  *avm1-res-val* (mem 64 (+ e +ent-val+)))
            1)))))

(defun avm1-obj-set (cpu obj key-str tag val)
  "set property KEY-STR on OBJ to (TAG, VAL); returns 1 on success, 0 if full"
  (declare (type avm1 cpu) (type (unsigned-byte 32) obj key-str)
           (type (unsigned-byte 8) tag) (type (unsigned-byte 64) val))
  (when (= obj 0) (return-from avm1-obj-set 0))
  (with-isa (avm1)
    (let ((idx (avm1-obj-find obj key-str))
          (ents (mem 32 (+ obj +obj-entries+))))
      (declare (type (unsigned-byte 32) idx ents))
      (when (/= idx #xFFFFFFFF)
        (let ((e (+ ents (* idx +ent-size+))))
          (set-mem 32 (+ e +ent-tag+) tag)
          (set-mem 64 (+ e +ent-val+) val)
          (return-from avm1-obj-set 1)))
      (let ((cnt (mem 32 (+ obj +obj-count+)))
            (cap (mem 32 (+ obj +obj-cap+))))
        (declare (type (unsigned-byte 32) cnt cap))
        (when (>= cnt cap)
          (let* ((ncap (* cap 2))
                 (nents (avm1-alloc cpu (wrap 32 (* ncap +ent-size+)))))
            (when (= nents 0) (return-from avm1-obj-set 0))
            (let ((i 0))
              (declare (type (unsigned-byte 32) i))
              (loop (when (>= i (* cnt +ent-size+)) (return))
                    (set-mem 8 (+ nents i) (mem 8 (+ ents i)))
                    (setq i (+ i 1))))
            (set-mem 32 (+ obj +obj-cap+) ncap)
            (set-mem 32 (+ obj +obj-entries+) nents)
            (setq ents nents)))
        (let ((e (+ ents (* cnt +ent-size+))))
          (set-mem 32 (+ e +ent-key+) key-str)
          (set-mem 32 (+ e +ent-tag+) tag)
          (set-mem 64 (+ e +ent-val+) val)
          (set-mem 32 (+ obj +obj-count+) (+ cnt 1))
          1)))))

;;; ECMA-262 / AVM1 type conversions

(defun avm1-to-f64 (tag val)
  "convert tagged value (TAG, VAL) to IEEE binary64 bits"
  (declare (type (unsigned-byte 8) tag) (type (unsigned-byte 64) val))
  (cond ((= tag +t-num+) val)
        ((= tag +t-int+) (int-to-f :f64 :rne (sext 32 val)))
        ((= tag +t-bool+) (if (/= val 0) #x3FF0000000000000 0))
        ((= tag +t-null+) 0)
        ((= tag +t-undef+) #x7FF8000000000000)         ; NaN (SWF 5+; SWF 4 uses 0)
        (t #x7FF8000000000000)))

(defun avm1-to-i32 (tag val)
  "convert tagged value (TAG, VAL) to signed 32-bit integer wrapped to u32"
  (declare (type (unsigned-byte 8) tag) (type (unsigned-byte 64) val))
  (if (= tag +t-int+)
      (wrap 32 val)
      (let ((d (avm1-to-f64 tag val)))
        (declare (type (unsigned-byte 64) d))
        (if (or (fnan-p :f64 d) (finf-p :f64 d) (fzero-p :f64 d))
            0
            ;; ToInt32: truncate toward zero, modulo 2^32
            (wrap 32 (fcvt-to-int :f64 :rtz d -4611686018427387904 4611686018427387903))))))

(defun avm1-to-u32 (tag val)
  (declare (type (unsigned-byte 8) tag) (type (unsigned-byte 64) val))
  (wrap 32 (avm1-to-i32 tag val)))

(defun avm1-to-bool (tag val)
  "1 if truthy, 0 if falsy [SWF19]"
  (declare (type (unsigned-byte 8) tag) (type (unsigned-byte 64) val))
  (cond ((= tag +t-bool+) (b2i (/= val 0)))
        ((= tag +t-int+) (b2i (/= (wrap 32 val) 0)))
        ((= tag +t-num+) (if (or (fnan-p :f64 val) (fzero-p :f64 val)) 0 1))
        ((or (= tag +t-undef+) (= tag +t-null+)) 0)
        ((= tag +t-str+) (b2i (> (with-isa (avm1) (mem 32 (+ (wrap 32 val) +str-len+))) 0)))
        (t 1)))
