;;;; obj.lisp - handles, the dispatcher objects' calls, the threads' calls, IRQL, DPCs, timers, interrupts.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A handle is (slot + 1) * 4, as the console's handle table gives
;;;; multiples of 4 *(unverified)*. It names an object: a thread (its
;;;; ETHREAD), a file (io.lisp; its body a notification event, signaled: the
;;;; kernel's I/O is done when its call returns), a symbolic link. The
;;;; handle -2 is the current thread (NtCurrentThread). The objects'
;;;; reference counts are not modelled: ObfDereferenceObject does nothing,
;;;; and a handle's object lives until NtClose.
;;;;
;;;; The bodies follow [NXDK]'s prototypes (xboxkrnl.h) for the arguments
;;;; and the structures; what the kernel does with them is NT's, as Windows
;;;; 2000's documentation tells it *(unverified against the Xbox's kernel)*.

(in-package :sys.xbox.kernel)

(defconstant +handles+ 1024)
(defconstant +h-free+ 0)
(defconstant +h-thread+ 1)
(defconstant +h-file+ 2)
(defconstant +h-link+ 3)
(defconstant +current-thread+ #xFFFFFFFE)

(declaim (type (simple-array u8 (1024)) *h-kind*) (type (simple-array u32 (1024)) *h-obj* *h-aux*)
         (type (simple-array u8 (4096)) *o-used*) (type u32 *handles-live*))
(defparameter *h-kind* (make-array 1024 :element-type 'u8 :initial-element 0))
(defparameter *h-obj* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *h-aux* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *o-used* (make-array 4096 :element-type 'u8 :initial-element 0))
(defparameter *handles-live* 0)

(defun handles-reset ()
  (dotimes (i +handles+) (setf (aref *h-kind* i) +h-free+))
  (dotimes (i +objs+) (setf (aref *o-used* i) 0))
  (setq *handles-live* 0)
  nil)

(defun obj-alloc ()
  "a body of +OBJ-SIZE+ bytes in the kernel's pool, zeroed -> its address, or 0"
  (dotimes (i +objs+ 0)
    (when (= (aref *o-used* i) 0)
      (setf (aref *o-used* i) 1)
      (let ((a (+ +obj-base+ (* i +obj-size+)))) (mem-zero a +obj-size+) (return a)))))

(defun obj-free (a)
  (declare (type u32 a))
  (when (and (>= a +obj-base+) (< a (+ +obj-base+ (* +objs+ +obj-size+))))
    (setf (aref *o-used* (floor (- a +obj-base+) +obj-size+)) 0))
  nil)

(defun handle-new (kind obj aux)
  "a handle of KIND to OBJ -> its value, or 0 when the table is full"
  (declare (type u8 kind) (type u32 obj aux))
  (dotimes (i +handles+ 0)
    (when (= (aref *h-kind* i) +h-free+)
      (setf (aref *h-kind* i) kind (aref *h-obj* i) obj (aref *h-aux* i) aux)
      (setq *handles-live* (+ *handles-live* 1))
      (return (* 4 (+ i 1))))))

(defun handle-slot (h)
  "the slot of handle H, or -1 when it names nothing"
  (declare (type u32 h))
  (if (and (= (mod h 4) 0) (> h 0) (<= h (* 4 +handles+)) (/= (aref *h-kind* (- (floor h 4) 1)) +h-free+))
      (- (floor h 4) 1)
      -1))

(defun handle-object (h)
  "the dispatcher object handle H names (the current thread's for -2) -> its address, or 0"
  (declare (type u32 h))
  (if (= h +current-thread+)
      (ethread-of *cur*)
      (let ((s (handle-slot h)))
        (declare (type (signed-byte 32) s))
        (if (< s 0) 0 (aref *h-obj* s)))))

(defkernel "NtClose" (handle)
  (let ((s (handle-slot handle)))
    (declare (type (signed-byte 32) s))
    (if (< s 0)
        +status-invalid-handle+
        (progn
          (cond ((= (aref *h-kind* s) +h-file+) (io-close (aref *h-aux* s)) (obj-free (aref *h-obj* s)))
                ((= (aref *h-kind* s) +h-thread+) (setf (aref *t-handle* (aref *h-aux* s)) 0)))
          (setf (aref *h-kind* s) +h-free+)
          (setq *handles-live* (- *handles-live* 1))
          +ok+))))

;; ObReferenceObjectByHandle(Handle, ObjectType, Object*): the object's address; a type given must be
;; the handle's (PsThreadObjectType, IoFileObjectType)
(defkernel "ObReferenceObjectByHandle" (handle type out)
  (let ((o (handle-object handle)) (s (handle-slot handle)))
    (declare (type (signed-byte 32) s))
    (cond ((= o 0) +status-invalid-handle+)
          ((and (/= type 0)
                (/= type (if (or (= handle +current-thread+) (and (>= s 0) (= (aref *h-kind* s) +h-thread+)))
                             (kdata-addr 259)
                             (if (and (>= s 0) (= (aref *h-kind* s) +h-file+)) (kdata-addr 71) 0))))
           +status-object-type-mismatch+)
          (t (unless (= out 0) (wr32 out o)) +ok+))))

(defkernel "ObfDereferenceObject" (object) 0)

;;; ---- waits ---------------------------------------------------------------------------------------------

;; KeWaitForSingleObject(Object, WaitReason, WaitMode, Alertable, Timeout*)
(defkernel "KeWaitForSingleObject" (object reason mode alertable timeout)
  (setf (aref *t-wobj* (* *cur* +max-wait+)) object)
  (wait-objects *cur* 0 1 0 timeout))

;; NtWaitForSingleObject(Handle, Alertable, Timeout*)
(defkernel "NtWaitForSingleObject" (handle alertable timeout)
  (let ((o (handle-object handle)))
    (if (= o 0)
        +status-invalid-handle+
        (progn (setf (aref *t-wobj* (* *cur* +max-wait+)) o)
               (wait-objects *cur* 0 1 0 timeout)))))

;; NtWaitForSingleObjectEx(Handle, WaitMode, Alertable, Timeout*)
(defkernel "NtWaitForSingleObjectEx" (handle mode alertable timeout)
  (let ((o (handle-object handle)))
    (if (= o 0)
        +status-invalid-handle+
        (progn (setf (aref *t-wobj* (* *cur* +max-wait+)) o)
               (wait-objects *cur* 0 1 0 timeout)))))

;; KeDelayExecutionThread(WaitMode, Alertable, Interval*)
(defkernel "KeDelayExecutionThread" (mode alertable interval)
  (let ((d (timeout-deadline interval)))
    (declare (type u64 d))
    (if (or (= interval 0) (<= d *ticks*))
        ;; a zero interval gives the CPU to another ready thread of its priority
        (progn (setf (aref *t-seq* *cur*) (next-seq)) (setq *slice-end* *ticks* *k-resched* 1) +ok+)
        (progn (thread-block *cur* +w-sleep+ d) +ok+))))

;; KeSetEvent(Event, Increment, Wait) -> the previous state
(defkernel "KeSetEvent" (event increment wait)
  (let ((was (rd32 (+ event 4))))
    (wr32 (+ event 4) 1)
    (wake-check)
    was))

;; NtSetEvent(EventHandle, PreviousState*)
(defkernel "NtSetEvent" (handle previous)
  (let ((o (handle-object handle)))
    (if (= o 0)
        +status-invalid-handle+
        (progn (unless (= previous 0) (wr32 previous (rd32 (+ o 4))))
               (wr32 (+ o 4) 1)
               (wake-check)
               +ok+))))

;;; ---- critical sections [NXDK] (RTL_CRITICAL_SECTION: a synchronization event's header, LockCount at 10h,
;;; RecursionCount at 14h, OwningThread at 18h) --------------------------------------------------------------

(defkernel "RtlInitializeCriticalSection" (cs)
  (mem-zero cs 28)
  (wr8 cs +ko-event-sync+) (wr8 (+ cs 2) 4)
  (wr32 (+ cs 8) (+ cs 8)) (wr32 (+ cs 12) (+ cs 8))
  (wr32 (+ cs 16) #xFFFFFFFF)
  0)

(defkernel "RtlEnterCriticalSection" (cs)
  (let ((me (ethread-of *cur*)) (n (wrap 32 (+ (rd32 (+ cs 16)) 1))))
    (declare (type u32 n))
    (wr32 (+ cs 16) n)
    (cond ((= n 0) (wr32 (+ cs 24) me) (wr32 (+ cs 20) 1))
          ((= (rd32 (+ cs 24)) me) (wr32 (+ cs 20) (+ (rd32 (+ cs 20)) 1)))
          (t (setf (aref *t-cs* *cur*) cs)
             (thread-block *cur* +w-cs+ 0)))
    0))

(defkernel "RtlLeaveCriticalSection" (cs)
  (let ((r (wrap 32 (- (rd32 (+ cs 20)) 1))))
    (declare (type u32 r))
    (wr32 (+ cs 20) r)
    (wr32 (+ cs 16) (wrap 32 (- (rd32 (+ cs 16)) 1)))
    (when (= r 0)
      (wr32 (+ cs 24) 0)
      ;; a waiter: the section's event signaled, and the waiter takes the section
      (unless (logbitp 31 (rd32 (+ cs 16)))
        (wr32 (+ cs 4) 1)
        (wake-check)))
    0))

;;; ---- threads -------------------------------------------------------------------------------------------

;; PsCreateSystemThreadEx(ThreadHandle*, ThreadExtensionSize, KernelStackSize, TlsDataSize, ThreadId*,
;; StartRoutine, StartContext, CreateSuspended, DebuggerThread, SystemRoutine): the thread runs
;; SystemRoutine(StartRoutine, StartContext) when SystemRoutine is given, else StartRoutine(StartContext)
;; *(unverified: XAPI's CreateThread gives its own startup as SystemRoutine)*; when that returns, the thread ends
(defkernel "PsCreateSystemThreadEx" (handle-out ext stack tls id-out start context suspended debugger system)
  (let ((i (thread-free-slot)))
    (declare (type (signed-byte 32) i))
    (cond ((< i 0) +status-insufficient-resources+)
          ((not (thread-make i (if (= system 0) start system) stack tls +base-priority+))
           +status-no-memory+)
          (t
           (thread-push i context)
           (unless (= system 0) (thread-push i start))
           (thread-push i (+ +trap-base+ (* 4 +trap-thread-end+)))
           (let ((h (handle-new +h-thread+ (ethread-of i) i)))
             (setf (aref *t-handle* i) h)
             (unless (= handle-out 0) (wr32 handle-out h))
             (unless (= id-out 0) (wr32 id-out h)))
           (when (/= suspended 0) (setf (aref *t-state* i) +t-suspended+))
           (setq *k-resched* 1)
           +ok+))))

;; PsTerminateSystemThread(ExitStatus): the current thread ends
(defkernel "PsTerminateSystemThread" (status)
  (setq *k-no-return* 1)
  (thread-end *cur* status)
  0)

;; KeSetBasePriorityThread(Thread, Increment) -> the previous increment; the priority is 8 + the
;; increment, within 1 .. 31 *(unverified)*
(defkernel "KeSetBasePriorityThread" (thread increment)
  (let ((i (thread-of-ethread thread)))
    (declare (type (signed-byte 32) i))
    (if (< i 0)
        0
        (let ((old (wrap 32 (- (aref *t-prio* i) +base-priority+)))
              (p (min 31 (max 1 (+ +base-priority+ (sext 32 increment))))))
          (setf (aref *t-prio* i) p)
          (wr8 (+ thread #x32) p)
          (setq *k-resched* 1)
          old))))

;;; ---- IRQL: the KPCR's byte at 24h. A thread at DISPATCH_LEVEL (2) or above keeps the CPU (schedule) ----

(defmacro irql () `(rd8 (+ (kpcr-of *cur*) #x24)))

(defkernel "KeRaiseIrqlToDpcLevel" ()
  (let ((old (irql))) (wr8 (+ (kpcr-of *cur*) #x24) 2) old))
(defkernel "KfRaiseIrql" (new)
  (let ((old (irql))) (wr8 (+ (kpcr-of *cur*) #x24) new) old))
(defkernel "KfLowerIrql" (new)
  (wr8 (+ (kpcr-of *cur*) #x24) new)
  (setq *k-resched* 1)
  0)

;;; ---- DPCs and timers -----------------------------------------------------------------------------------

;; KeInitializeDpc(Dpc, DeferredRoutine, DeferredContext); the DPC's type 13h *(unverified)*
(defkernel "KeInitializeDpc" (dpc routine context)
  (mem-zero dpc 28)
  (wr16 dpc #x13) (wr32 (+ dpc #xC) routine) (wr32 (+ dpc #x10) context)
  0)
(defkernel "KeInsertQueueDpc" (dpc a1 a2) (dpc-queue dpc a1 a2))
(defkernel "KeRemoveQueueDpc" (dpc) (dpc-remove dpc))

;; KeInitializeTimerEx(Timer, Type): a notification (0) or synchronization (1) timer, not signaled
(defkernel "KeInitializeTimerEx" (timer type)
  (mem-zero timer 40)
  (wr8 timer (+ +ko-timer-notification+ (logand type 1))) (wr8 (+ timer 2) 10)
  (wr32 (+ timer 8) (+ timer 8)) (wr32 (+ timer 12) (+ timer 8))
  0)

;; KeSetTimer(Timer, DueTime (a LARGE_INTEGER by value), Dpc) -> TRUE when it was set already
(defkernel "KeSetTimer" (timer due-lo due-hi dpc)
  (wr32 (+ timer #x10) due-lo) (wr32 (+ timer #x14) due-hi)
  (let ((r (timer-set timer (timeout-deadline (+ timer #x10)) 0 dpc)))
    (declare (type (signed-byte 32) r))
    (setq *k-resched* 1)
    (if (< r 0) (progn (say 0 "kernel: KeSetTimer: more than 64 timers are set; this one is refused") 0) r)))

(defkernel "KeCancelTimer" (timer) (timer-cancel timer))

;; KeQuerySystemTime(CurrentTime*)
(defkernel "KeQuerySystemTime" (out) (wr64 out (systime-now)) 0)

;; KeStallExecutionProcessor(MicroSeconds): the time goes on by that much
(defkernel "KeStallExecutionProcessor" (us)
  (setq *ticks* (+ *ticks* (* us (floor +cpu-hz+ 1000000))))
  0)

;;; ---- interrupts --------------------------------------------------------------------------------------
;;; A KINTERRUPT [NXDK] (xboxkrnl.h): ServiceRoutine at 0, ServiceContext at 4, BusInterruptLevel at 8, Irql
;;; at 0Ch, Connected at 10h, ShareVector at 11h, Mode at 12h, ServiceCount at 14h. A connected one is kept
;;; by its bus level (one a level; a second is refused). When the machine raises a level (HLE-INTERRUPT: the
;;; GPU's line, bus.lisp), its routine runs on the DPC thread, above every other thread (stdcall: the
;;; KINTERRUPT, its context; it returns a BOOLEAN) with the return address the trap +TRAP-ISR-DONE+; then the
;;; queued DPCs run. A level raised while the DPC thread runs a DPC waits for that DPC's end; one raised
;;; while its routine runs is not taken again (the routine reads the device's state itself). A thread at
;;; DISPATCH_LEVEL or above keeps the CPU until it lowers its IRQL *(unverified: the console preempts it
;;; at the device's IRQL)*.

(defconstant +irq-levels+ 32)
(declaim (type (simple-array u32 (32)) *irq-obj*) (type u32 *irq-pending* *irq-said*) (type u8 *in-isr*)
         (type u64 *isrs-run*))
(defparameter *irq-obj* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *irq-pending* 0)      ; the levels raised while the DPC thread ran a DPC, a bit each
(defparameter *in-isr* 0)           ; 1 while a routine runs
(defparameter *isrs-run* 0)
(defparameter *irq-said* 0)         ; the levels raised with no routine connected, said one time each

(defun irq-reset ()
  (dotimes (i +irq-levels+) (setf (aref *irq-obj* i) 0))
  (setq *irq-pending* 0 *in-isr* 0 *isrs-run* 0 *irq-said* 0)
  nil)

;; HalGetInterruptVector(BusInterruptLevel, Irql*) -> the vector: the level + 30h, the IRQL 26 - the level
;; *(unverified)*
(defkernel "HalGetInterruptVector" (level irql-out)
  (unless (= irql-out 0) (wr8 irql-out (- 26 (min level 26))))
  (+ level #x30))

;; KeInitializeInterrupt(Interrupt, ServiceRoutine, ServiceContext, Vector, Irql, InterruptMode, ShareVector)
(defkernel "KeInitializeInterrupt" (interrupt routine context vector irql mode share)
  (mem-zero interrupt #x18)
  (wr32 interrupt routine) (wr32 (+ interrupt 4) context) (wr32 (+ interrupt 8) (- vector #x30))
  (wr32 (+ interrupt 12) irql) (wr8 (+ interrupt #x11) share) (wr8 (+ interrupt #x12) mode)
  0)

;; KeConnectInterrupt(Interrupt) -> TRUE when it is connected now
(defkernel "KeConnectInterrupt" (interrupt)
  (let ((level (rd32 (+ interrupt 8))))
    (cond ((or (>= level +irq-levels+) (/= (rd8 (+ interrupt #x10)) 0)) 0)
          ((/= (aref *irq-obj* level) 0)
           (say 0 "kernel: KeConnectInterrupt: a second routine at level " (udec level)
                " (a shared level) is not described yet: refused")
           0)
          (t (setf (aref *irq-obj* level) interrupt) (wr8 (+ interrupt #x10) 1) 1))))

;; KeDisconnectInterrupt(Interrupt) -> TRUE when it was connected
(defkernel "KeDisconnectInterrupt" (interrupt)
  (let ((level (rd32 (+ interrupt 8))))
    (if (or (>= level +irq-levels+) (/= (aref *irq-obj* level) interrupt))
        0
        (progn (setf (aref *irq-obj* level) 0) (wr8 (+ interrupt #x10) 0) 1))))

(defun isr-start (level)
  "the routine connected at LEVEL starts on the DPC thread"
  (declare (type u32 level))
  (let ((k (aref *irq-obj* level)) (i +dpc-thread+))
    (let ((c (tcpu i)))
      (setq *in-isr* 1 *isrs-run* (+ *isrs-run* 1) *irq-pending* (logand *irq-pending* (lognot (ash 1 level))))
      (wr32 (+ k #x14) (+ (rd32 (+ k #x14)) 1))
      (setf (gr c 4) *dpc-top*)
      (thread-push i (rd32 (+ k 4))) (thread-push i k) (thread-push i (+ +trap-base+ (* 4 +trap-isr-done+)))
      (setf (i386-eip c) (rd32 k))
      (setf (aref *t-state* i) +t-ready+ (aref *t-wait-kind* i) 0 (aref *t-wake-at* i) 0 (aref *t-seq* i) (next-seq))))
  nil)

(defun isr-done () "the routine returned" (setq *in-isr* 0) nil)

(defun isr-next ()
  "the DPC thread is free: a pending level's routine -> T, or NIL"
  (dotimes (l +irq-levels+ nil)
    (when (logbitp l *irq-pending*)
      (if (= (aref *irq-obj* l) 0)
          (setq *irq-pending* (logand *irq-pending* (lognot (ash 1 l))))
          (progn (isr-start l) (return t))))))

(defun hle-interrupt (level)
  "the machine raised LEVEL: its routine runs now on the DPC thread, or after the DPC that runs there"
  (declare (type u32 level))
  (cond ((>= level +irq-levels+) nil)
        ((= (aref *irq-obj* level) 0)
         (unless (logbitp level *irq-said*)
           (setq *irq-said* (logior *irq-said* (ash 1 level)))
           (say 1 "kernel: level " (udec level) " is raised and no routine is connected there")))
        ((= *in-isr* 1) nil)
        ((and (= (aref *t-state* +dpc-thread+) +t-wait+) (= (aref *t-wait-kind* +dpc-thread+) +w-idle+))
         (isr-start level)
         ;; the scheduler at the next instruction (the call can come from a store in the middle of one)
         (setq *event-at* *ticks*))
        (t (setq *irq-pending* (logior *irq-pending* (ash 1 level)))))
  nil)

;; KeSynchronizeExecution(Interrupt, SynchronizeRoutine, SynchronizeContext) -> the routine's result: the
;; routine is called in the caller's place (a tail call), with its context, to return to the caller
(defkernel "KeSynchronizeExecution" (interrupt routine context)
  (let ((ret (rd32 (gr c 4))) (sp (+ (gr c 4) 16)))
    (setq *k-no-return* 1)
    (wr32 (- sp 4) context) (wr32 (- sp 8) ret)
    (setf (gr c 4) (- sp 8) (i386-eip c) routine)
    0))
