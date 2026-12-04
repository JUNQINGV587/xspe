;;;; object.lisp - the JVM's objects: ldc, fields, invocation and return, new, checkcast, instanceof, athrow, monitors.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; These instructions name a class, a field or a method through the
;;;; run-time constant pool ([JVMS21] 5.1). Resolving a symbolic reference
;;;; (5.4.3: loading, linking, access checks, class initialization) is the
;;;; runtime's (src/sys/jvm), not the instruction's: the instruction reads
;;;; the RCP entry (state.lisp), and while it is 0 it raises :unresolved
;;;; with the entry's index, writing nothing else. The runtime resolves the
;;;; entry and runs the instruction again. Without a runtime the thread
;;;; stops there, the index named: the HLE layer can be taken away (the
;;;; repository's HLE/LLE rule), and the instructions stay described.
;;;;
;;;; What the instructions do with a resolved entry is described here, on
;;;; the object model of state.lisp:
;;;;
;;;;   fields     a field's bytes by its kind (the descriptor's first
;;;;              character): B Z 1, C S 2, I F L [ 4, J D 8. A load
;;;;              sign-extends B and S, zero-extends Z and C ([JVMS21]
;;;;              2.11.1); a long or a double is two slots. putfield and
;;;;              putstatic of a boolean keep bit 0 ([JVMS9] 6.5.putfield;
;;;;              :bool-narrow)
;;;;   invoke*    the target is the resolved method (invokestatic,
;;;;              invokespecial: the runtime resolves invokespecial to the
;;;;              method it selects, [JVMS21] 6.5.invokespecial, ACC_SUPER
;;;;              by the model's :super-always), the receiver's vtable entry
;;;;              at the method's index (invokevirtual), or the receiver's
;;;;              itable entry of the method's key (invokeinterface). A new
;;;;              frame takes the arguments as its first locals ([JVMS21]
;;;;              2.6.1): lp moves down to the first argument, so nothing is
;;;;              copied. Its link (7 slots after max_locals) keeps the
;;;;              caller's registers. A synchronized method enters the
;;;;              monitor of its receiver, or of its class's Class object
;;;;              ([JVMS21] 2.11.10), before its first instruction
;;;;   returns    the value (none, one slot, two) goes where the caller's
;;;;              arguments were, the caller's registers come back, and pc
;;;;              goes past the invoke; ireturn narrows to the method's
;;;;              return type ([JVMS9] 6.5.ireturn; :bool-narrow). The
;;;;              outermost frame's return halts the thread, its value at lp
;;;;   new        an instance of the class's size, zero (2.3, 2.4)
;;;;   monitors   an object's monitor is its owner and entry count ([JVMS21]
;;;;              6.5.monitorenter): entering a monitor that another thread
;;;;              owns raises :monitor-block, for the scheduler to block the
;;;;              thread and run the instruction again later
;;;;
;;;; A native method raises :native with its record: the runtime runs it
;;;; (pops the arguments, pushes the result, moves pc past the invoke), as a
;;;; system call is a machine's. invokedynamic's call site is the method
;;;; record the runtime's bootstrap gave the RCP entry: one site per entry,
;;;; where [JVMS21] 5.4.3.6 has one per instruction (a gap).
;;;;
;;;; DELIVER (the step's, after an instruction raised) is the exception
;;;; mechanism of [JVMS21] 2.10: the virtual machine's own exceptions become
;;;; an instance of the class the runtime gave in xcls (its constructor is
;;;; not run: a gap, so its message and stack trace are null), athrow's is
;;;; the object thrown; then the exception tables of the frames are
;;;; searched from the current one outward.

(in-package :isa.jvm)

;;; the RCP and the records
(defmacro rcp-u64 (i) `(logior (ash (rcp-value ,i) 32) (rcp-value (+ ,i 1))))
(defmacro rec (r off) `(mem 32 (+ ,r ,off)))

;;; field values by kind (the header)
(defmacro kind-wide-p (k) `(or (= ,k 74) (= ,k 68)))                    ; J D
(defmacro field-read (k a)
  `(case ,k
     (66 (wrap 32 (sext 8 (mem 8 ,a))))                                 ; B
     (90 (mem 8 ,a))                                                     ; Z
     (67 (mem 16 ,a))                                                    ; C
     (83 (wrap 32 (sext 16 (mem 16 ,a))))                                ; S
     ((74 68) (mem 64 ,a))                                               ; J D
     (t (mem 32 ,a))))                                                   ; I F L [
(defmacro field-write (k a v)
  `(case ,k
     (90 (set-mem 8 ,a (feature-case (:bool-narrow (logand ,v 1)) (t (wrap 8 ,v)))))
     (66 (set-mem 8 ,a (wrap 8 ,v)))
     ((67 83) (set-mem 16 ,a (wrap 16 ,v)))
     ((74 68) (set-mem 64 ,a ,v))
     (t (set-mem 32 ,a (wrap 32 ,v)))))

;; push the value V of kind K (two slots for J and D)
(defmacro push-kind (k v)
  (let ((g (gensym "V")))
    `(let ((,g ,v))
       (if (kind-wide-p ,k)
           (progn (set-stack-u64 0 ,g) (move-sp 2))
           (progn (set-stack-u32 0 (wrap 32 ,g)) (move-sp 1))))))
(defmacro kind-slots (k) `(if (kind-wide-p ,k) 2 1))
;; the value of kind K on the top of the stack
(defmacro top-kind (k) `(if (kind-wide-p ,k) (stack-u64 -2) (stack-u32 -1)))

;;; ldc: Integer and Float their bits; String, Class (its java.lang.Class
;;; object), MethodType, MethodHandle and Dynamic their resolved reference
;;; [JVMS21] 6.5.ldc, 5.4.3.5, 5.4.3.6
(defmacro ldc-value (i)
  `(let ((tag (rcp-tag ,i)) (v (rcp-value ,i)))
     (if (= tag +cp-class+) (rec v +class-mirror+) v)))
(defmacro ldc-unresolved-p (i)
  `(let ((tag (rcp-tag ,i)) (v (rcp-value ,i)))
     (and (/= tag +cp-integer+) (/= tag +cp-float+)
          (or (= v 0) (and (= tag +cp-class+) (= (rec v +class-mirror+) 0))))))

(defjvm ldc () (:trap ((ldc-unresolved-p index) :unresolved :address index))
  (set-stack-u32 0 (ldc-value index)) (move-sp 1))
(defjvm ldc_w () (:trap ((ldc-unresolved-p index) :unresolved :address index))
  (set-stack-u32 0 (ldc-value index)) (move-sp 1))
;; Long and Double: the high word in entry i, the low in i + 1 [JVMS21] 4.4.5
(defjvm ldc2_w ()
  (:trap ((= (rcp-tag index) +cp-dynamic+) :refused :address +refuse-ldc-kind+))
  (set-stack-u64 0 (rcp-u64 index)) (move-sp 2))

;;; fields
(defjvm getstatic () (:trap ((= (rcp-value index) 0) :unresolved :address index))
  (let ((f (rcp-value index)))
    (push-kind (rec f +field-kind+) (field-read (rec f +field-kind+) (rec f +field-where+)))))
(defjvm putstatic () (:trap ((= (rcp-value index) 0) :unresolved :address index))
  (let* ((f (rcp-value index)) (k (rec f +field-kind+)))
    (field-write k (rec f +field-where+) (top-kind k))
    (move-sp (- (kind-slots k)))))
(defjvm getfield (o)
  (:trap ((= (rcp-value index) 0) :unresolved :address index) ((= o 0) :null-pointer))
  (let ((f (rcp-value index)))
    (move-sp -1)
    (push-kind (rec f +field-kind+) (field-read (rec f +field-kind+) (+ o (rec f +field-where+))))))
;; the objectref is below the value: at -2 for one slot, -3 for two
(defmacro putfield-object () `(stack-u32 (- -1 (kind-slots (rec (rcp-value index) +field-kind+)))))
(defjvm putfield ()
  (:trap ((= (rcp-value index) 0) :unresolved :address index) ((= (putfield-object) 0) :null-pointer))
  (let* ((f (rcp-value index)) (k (rec f +field-kind+)))
    (field-write k (+ (putfield-object) (rec f +field-where+)) (top-kind k))
    (move-sp (- -1 (kind-slots k)))))

;;; invocation
;; the receiver of method record M: the deepest of its argument slots
(defmacro receiver (m) `(stack-u32 (- (rec ,m +method-args+))))
;; the frame's room: the new frame's link and operand stack below 65536
(defmacro frame-room-p (m)
  `(<= (+ (reg sp) (- (rec ,m +method-args+)) (rec ,m +method-locals+) +link-slots+ (rec ,m +method-stack+)) 65535))
;; the object whose monitor a synchronized method M takes (the header)
(defmacro lock-object (m)
  `(if (logtest (rec ,m +method-flags+) +acc-static+)
       (rec (rec ,m +method-class+) +class-mirror+)
       (receiver ,m)))
(defmacro sync-p (m) `(logtest (rec ,m +method-flags+) +acc-synchronized+))
(defmacro monitor-busy-p (o) `(let ((w (rec ,o +obj-owner+))) (and (/= w 0) (/= w (reg tid)))))

;; the traps of calling the selected method M, after the receiver's
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun call-traps (m)
    `(((logtest (rec ,m +method-flags+) +acc-abstract+) :abstract-method)
    ((logtest (rec ,m +method-flags+) +acc-native+) :native :address ,m)
    ((not (frame-room-p ,m)) :stack-overflow)
    ((and (sync-p ,m) (= (lock-object ,m) 0)) :refused :address +refuse-no-mirror+)
    ((and (sync-p ,m) (monitor-busy-p (lock-object ,m))) :monitor-block :address (lock-object ,m)))))

;; an invoke: TRAPS, then the call of the method TARGET selects
(defmacro definvoke (name options traps target)
  `(defjvm ,name () ,@options (:trap ,@traps ,@(call-traps target)) (enter-frame ,target)))

;; the new frame of M, entered: its link written, the registers moved,
;; the monitor taken, a branch to its code[0]
(defmacro enter-frame (m)
  (let ((g (gensym "M")))
    `(let* ((,g ,m)
            (nlp (wrap 16 (- (reg sp) (rec ,g +method-args+))))
            (nfl (wrap 16 (+ nlp (rec ,g +method-locals+))))
            (lock (if (sync-p ,g) (lock-object ,g) 0)))
       (set-reg slot (wrap 16 (+ nfl +link-pc+)) (insn-pc))
       (set-reg slot (wrap 16 (+ nfl +link-lp+)) (reg lp))
       (set-reg slot (wrap 16 (+ nfl +link-fl+)) (reg fl))
       (set-reg slot (wrap 16 (+ nfl +link-cb+)) (reg cb))
       (set-reg slot (wrap 16 (+ nfl +link-cp+)) (reg cp))
       (set-reg slot (wrap 16 (+ nfl +link-mth+)) (reg mth))
       (set-reg slot (wrap 16 (+ nfl +link-lock+)) lock)
       (when (/= lock 0)
         (set-mem 32 (+ lock +obj-owner+) (reg tid))
         (set-mem 32 (+ lock +obj-count+) (wrap 32 (+ (rec lock +obj-count+) 1))))
       (set-reg lp nlp)
       (set-reg fl nfl)
       (set-reg sp (wrap 16 (+ nfl +link-slots+)))
       (set-reg depth (wrap 16 (+ (reg depth) 1)))
       (set-reg cb (rec ,g +method-code+))
       (set-reg cp (rec (rec ,g +method-class+) +class-rcp+))
       (set-reg mth ,g)
       (branch-to (rec ,g +method-code+)))))

;; the method invokevirtual selects: the vtable entry of the receiver's class
(defmacro virtual-target (m)
  `(if (= (rec ,m +method-index+) #xFFFFFFFF)
       ,m
       (rec (rec (object-class (receiver ,m)) +class-vtable+) (* 4 (rec ,m +method-index+)))))

;; invokeinterface's: the itable entry of the method's key, or 0
(defun jvm-itable-find (cls key)
  (declare (type (unsigned-byte 32) cls key))
  (with-isa (jvm)
    (let ((p (rec cls +class-itable+)) (n (rec cls +class-nitable+)) (r 0) (k 0))
      (declare (type (unsigned-byte 32) r k))
      (loop (when (>= k n) (return))
            (when (= (mem 32 (+ p (* 8 k))) key) (setq r (mem 32 (+ p (* 8 k) 4))) (return))
            (setq k (+ k 1)))
      r)))

(defmacro m-index () `(rcp-value index))

(definvoke invokestatic () (((= (m-index) 0) :unresolved :address index)) (m-index))

(definvoke invokespecial ()
  (((= (m-index) 0) :unresolved :address index)
   ((= (receiver (m-index)) 0) :null-pointer))
  (m-index))

(definvoke invokevirtual ()
  (((= (m-index) 0) :unresolved :address index)
   ((= (receiver (m-index)) 0) :null-pointer)
   ((= (object-class (receiver (m-index))) 0) :refused :address +refuse-no-class+))
  (virtual-target (m-index)))

;; the receiver's class must implement the interface (IncompatibleClassChangeError),
;; and give the method (AbstractMethodError) [JVMS21] 6.5.invokeinterface
(defmacro interface-target (m) `(jvm-itable-find (object-class (receiver ,m)) (rec ,m +method-index+)))
(definvoke invokeinterface ()
  (((= (m-index) 0) :unresolved :address index)
   ((= (receiver (m-index)) 0) :null-pointer)
   ((= (object-class (receiver (m-index))) 0) :refused :address +refuse-no-class+)
   ((= (jvm-assignable (object-class (receiver (m-index))) (rec (m-index) +method-class+)) 0)
    :incompatible-class)
   ((= (interface-target (m-index)) 0) :abstract-method))
  (interface-target (m-index)))

(definvoke invokedynamic ((:feature :indy)) (((= (m-index) 0) :unresolved :address index)) (m-index))

;;; return
;; the value of a returning frame: N slots from the top, narrowed (ireturn)
(defmacro narrow-return (v)
  `(feature-case
     (:bool-narrow
      (let ((r (rec (reg mth) +method-ret+)))
        (cond ((= r +ret-boolean+) (logand ,v 1))
              ((= r +ret-byte+) (wrap 32 (sext 8 ,v)))
              ((= r +ret-char+) (wrap 16 ,v))
              ((= r +ret-short+) (wrap 32 (sext 16 ,v)))
              (t ,v))))
     (t ,v)))

(defmacro link (k) `(reg slot (wrap 16 (+ (reg fl) ,k))))
(defmacro lock-not-owned-p ()
  `(let ((o (link +link-lock+))) (and (/= o 0) (/= (rec o +obj-owner+) (reg tid)))))
;; leave the monitor a synchronized frame took
(defmacro release-lock ()
  `(let ((o (link +link-lock+)))
     (when (/= o 0)
       (let ((c (wrap 32 (- (rec o +obj-count+) 1))))
         (set-mem 32 (+ o +obj-count+) c)
         (when (= c 0) (set-mem 32 (+ o +obj-owner+) 0))))))
;; the bytes of the invoke at A (invokeinterface and invokedynamic: 5)
(defmacro invoke-length (a) `(let ((op (mem 8 ,a))) (if (or (= op #xb9) (= op #xba)) 5 3)))

;; the frame left: N slots of value V written at lp, the caller's registers back
(defmacro leave-frame (n v)
  `(let ((value ,v) (at (reg lp))
         (rpc (link +link-pc+)) (olp (link +link-lp+)) (ofl (link +link-fl+))
         (ocb (link +link-cb+)) (ocp (link +link-cp+)) (omth (link +link-mth+)))
     (release-lock)
     ;; the link is read first: with fewer locals than the value's slots,
     ;; the value is written over the link (a frame of 0 locals has its
     ;; link at lp)
     ,(case n
        (0 nil)
        (1 `(set-reg slot at (wrap 32 value)))
        (2 `(progn (set-reg slot at (wrap 32 value)) (set-reg slot (wrap 16 (+ at 1)) (ldb (byte 32 32) value)))))
     (if (= (reg depth) 0)
         (progn (setf (jvm-halt cpu) +halt-return+) (set-reg sp (wrap 16 (+ at ,n))))
         (progn
           (set-reg lp olp)
           (set-reg cb ocb)
           (set-reg cp ocp)
           (set-reg mth omth)
           (set-reg fl ofl)
           (set-reg sp (wrap 16 (+ at ,n)))
           (set-reg depth (wrap 16 (- (reg depth) 1)))
           (branch-to (+ rpc (invoke-length rpc)))))))

(defmacro defreturn (name names n value)
  `(defjvm ,name ,names (:trap ((lock-not-owned-p) :monitor-state)) (leave-frame ,n ,value)))
(defreturn ireturn (v) 1 (narrow-return v))
(defreturn freturn (v) 1 v)
(defreturn areturn (v) 1 v)
(defreturn lreturn (v) 2 v)
(defreturn dreturn (v) 2 v)
(defreturn return () 0 0)

;;; objects
(defjvm new ()
  (:trap ((= (rcp-value index) 0) :unresolved :address index)
         ((logtest (rec (rcp-value index) +class-flags+) (logior +acc-interface+ +acc-abstract+)) :instantiation)
         ((heap-full-p (rec (rcp-value index) +class-size+)) :refused :address +refuse-no-heap+))
  (heap-new (rec (rcp-value index) +class-size+) (rcp-value index) 0))

;; checkcast and instanceof resolve the class only for a non-null objectref
(defjvm checkcast (o)
  (:trap ((and (/= o 0) (= (rcp-value index) 0)) :unresolved :address index)
         ((and (/= o 0) (= (object-class o) 0)) :refused :address +refuse-no-class+)
         ((and (/= o 0) (= (jvm-assignable (object-class o) (rcp-value index)) 0)) :class-cast))
  o)
(defjvm instanceof (o)
  (:trap ((and (/= o 0) (= (rcp-value index) 0)) :unresolved :address index)
         ((and (/= o 0) (= (object-class o) 0)) :refused :address +refuse-no-class+))
  (if (= o 0) 0 (jvm-assignable (object-class o) (rcp-value index))))

;; athrow: the exception is the object, which DELIVER takes [JVMS21] 6.5.athrow
(defjvm athrow (o) (:trap ((= o 0) :null-pointer) (t :throw :address o)) nil)

;;; monitors
(defjvm monitorenter (o)
  (:trap ((= o 0) :null-pointer) ((monitor-busy-p o) :monitor-block :address o))
  (set-mem 32 (+ o +obj-owner+) (reg tid))
  (set-mem 32 (+ o +obj-count+) (wrap 32 (+ (rec o +obj-count+) 1))))
(defjvm monitorexit (o)
  (:trap ((= o 0) :null-pointer) ((/= (rec o +obj-owner+) (reg tid)) :monitor-state))
  (let ((c (wrap 32 (- (rec o +obj-count+) 1))))
    (set-mem 32 (+ o +obj-count+) c)
    (when (= c 0) (set-mem 32 (+ o +obj-owner+) 0))))

;;; the delivery of an exception (the step's, exec.lisp)
;; a new instance of the class the runtime gave for the exception CODE, or
;; 0 when there is none (no runtime) or no room
(defun jvm-new-throwable (cpu code)
  (declare (type jvm cpu) (type (unsigned-byte 8) code))
  (with-isa (jvm)
    (let ((cls (aref (jvm-xcls cpu) code)))
      (if (or (= cls 0) (heap-full-p (rec cls +class-size+)))
          0
          (heap-new (rec cls +class-size+) cls 0)))))

;; the handler of the Throwable OBJ: the first entry of the current
;; method's exception table whose range holds pc and whose catch type is 0
;; or a class of OBJ ([JVMS21] 2.10, 4.7.3); without one the frame is left
;; abruptly (its monitor released) and the caller's invoke is searched, up
;; to the outermost frame, which halts the thread with OBJ uncaught
(defun jvm-dispatch (cpu obj)
  (declare (type jvm cpu) (type (unsigned-byte 32) obj))
  (with-isa (jvm)
    (let ((s (object-class obj)))
      (loop
        (let ((p (rec (reg mth) +method-xtab+)) (n (rec (reg mth) +method-nxtab+))
              (off (wrap 32 (- (insn-pc) (reg cb)))) (h #xFFFFFFFF) (k 0))
          (declare (type (unsigned-byte 32) h k))
          (loop (when (>= k n) (return))
                (let ((e (+ p (* 16 k))))
                  (when (and (>= off (mem 32 e)) (< off (mem 32 (+ e 4)))
                             (or (= (mem 32 (+ e 12)) 0)
                                 (and (/= s 0) (= (jvm-assignable s (mem 32 (+ e 12))) 1))))
                    (setq h (mem 32 (+ e 8)))
                    (return)))
                (setq k (+ k 1)))
          (cond ((/= h #xFFFFFFFF)
                 (set-reg sp (wrap 16 (+ (reg fl) +link-slots+)))
                 (set-stack-u32 0 obj)
                 (move-sp 1)
                 (setf (jvm-pc cpu) (wrap 32 (+ (reg cb) h)) (jvm-npc cpu) (wrap 32 (+ (reg cb) h))
                       (jvm-exc cpu) 0 (jvm-xarg cpu) 0)
                 (return))
                ((= (reg depth) 0)
                 (release-lock)
                 (setf (jvm-halt cpu) +halt-uncaught+ (jvm-exc cpu) 0 (jvm-xarg cpu) obj)
                 (return))
                (t
                 (release-lock)
                 (let ((rpc (link +link-pc+)))
                   (set-reg sp (reg lp))
                   (set-reg lp (link +link-lp+))
                   (set-reg cb (link +link-cb+))
                   (set-reg cp (link +link-cp+))
                   (set-reg mth (link +link-mth+))
                   (set-reg fl (link +link-fl+))
                   (set-reg depth (wrap 16 (- (reg depth) 1)))
                   (setf (jvm-pc cpu) rpc (jvm-npc cpu) rpc)))))))
    nil))

;; the step's delivery: the virtual machine's own exceptions and athrow's
;; are dispatched; the others (and one whose class the runtime has not
;; given) stay pending, pc at the instruction
(defmacro deliver ()
  `(let ((code (jvm-exc cpu)))
     (when (or (and (>= code +exc-null+) (<= code +exc-instantiation+)) (= code +exc-throw+))
       (let ((obj (if (= code +exc-throw+) (jvm-xarg cpu) (jvm-new-throwable cpu code))))
         (when (/= obj 0) (jvm-dispatch cpu obj))))))
