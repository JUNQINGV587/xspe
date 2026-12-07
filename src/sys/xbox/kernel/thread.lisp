;;;; thread.lisp - the kernel's threads: their making and end, the scheduler, waits, the clock, timers, DPCs.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Up to +MAX-THREADS+ threads, each with its own IA-32 state (the
;;;; machine's *CPUS*), its KPCR (its FS base) and its ETHREAD in the
;;;; kernel's part of RAM (data.lisp). The last slot is the kernel's DPC
;;;; thread: it runs the queued DPCs' routines, above every other priority.
;;;;
;;;; The scheduler is NT's in outline [NXDK] (KTHREAD's Priority, Quantum)
;;;; *(unverified in detail)*: the ready thread of the highest priority (0
;;;; to 31; a thread starts at 8, KeSetBasePriorityThread moves it) runs;
;;;; among equals the one on the CPU keeps it for a quantum (+QUANTUM+ ticks:
;;;; 20 ms *(unverified)*), then the one ready longest. It runs after each
;;;; kernel call that changes which threads are ready, at a quantum's end and
;;;; at each timed event.
;;;;
;;;; A wait (KeWaitFor*, NtWaitFor*, KeDelayExecutionThread, a critical
;;;; section held by another thread) blocks the thread inside its call: the
;;;; trap has returned (EIP after the call), and the thread that satisfies the
;;;; wait writes the status into its EAX: the index of the object (WaitAny)
;;;; or 0, STATUS_TIMEOUT at the deadline. The objects are the dispatcher
;;;; headers in guest memory [NXDK] (DISPATCHER_HEADER: Type at 0,
;;;; SignalState at 4): an event, a semaphore, a mutant, a timer, a thread.
;;;; A synchronization event or timer is reset by the wait it satisfies, a
;;;; semaphore counts down, a mutant is owned (recursively by its owner).
;;;;
;;;; Time: one tick per instruction (params.lisp). KeTickCount (ms),
;;;; KeSystemTime and KeInterruptTime (100 ns) follow it, kept each
;;;; millisecond of the guest's time and at each kernel call; the system
;;;; time starts at +SYSTIME-BASE+ (2003-01-01 00:00 UTC, a FILETIME), so a
;;;; deterministic run reads the same dates each time.

(in-package :sys.xbox.kernel)

(defconstant +t-free+ 0)
(defconstant +t-ready+ 1)
(defconstant +t-wait+ 2)
(defconstant +t-dead+ 3)
(defconstant +t-suspended+ 4)

(defconstant +w-objects+ 0)       ; KeWaitFor*, NtWaitFor*
(defconstant +w-sleep+ 1)         ; KeDelayExecutionThread
(defconstant +w-cs+ 2)            ; RtlEnterCriticalSection: the section's event, then its ownership
(defconstant +w-idle+ 3)          ; the DPC thread with no DPC
(defconstant +max-wait+ 64)

(defconstant +dpc-thread+ (- +max-threads+ 1))
(defconstant +trap-thread-end+ 512)      ; a thread's routine returned
(defconstant +trap-dpc-done+ 513)        ; a DPC's routine returned
(defconstant +trap-isr-done+ 514)        ; an interrupt's routine returned (obj.lisp)
(defconstant +quantum+ (floor +cpu-hz+ 50))
(defconstant +ms-ticks+ (floor +cpu-hz+ 1000))
(defconstant +systime-base+ (* (+ 1041379200 11644473600) 10000000))
(defconstant +base-priority+ 8)

;; dispatcher object types [NXDK] (KOBJECTS)
(defconstant +ko-event-notification+ 0)
(defconstant +ko-event-sync+ 1)
(defconstant +ko-mutant+ 2)
(defconstant +ko-semaphore+ 5)
(defconstant +ko-thread+ 6)
(defconstant +ko-timer-notification+ 8)
(defconstant +ko-timer-sync+ 9)

(declaim (type (simple-array u8 (64)) *t-state* *t-wait-kind* *t-wait-all*)
         (type (simple-array u32 (64)) *t-prio* *t-wait-n* *t-cs* *t-stack* *t-stack-size* *t-handle* *t-tls*)
         (type (simple-array (signed-byte 32) (64)) *t-alloc*)
         (type (simple-array u64 (64)) *t-seq* *t-wake-at*)
         (type (simple-array u32 (4096)) *t-wobj*)
         (type u64 *seq* *slice-end* *clock-next*)
         (type u32 *threads-made* *threads-live* *switches*))
(defparameter *t-state* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *t-wait-kind* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *t-wait-all* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *t-prio* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *t-wait-n* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *t-cs* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *t-stack* (make-array 64 :element-type 'u32 :initial-element 0))        ; the stack's lowest byte
(defparameter *t-stack-size* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *t-handle* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *t-tls* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *t-alloc* (make-array 64 :element-type '(signed-byte 32) :initial-element -1))
(defparameter *t-seq* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *t-wake-at* (make-array 64 :element-type 'u64 :initial-element 0))   ; 0: no deadline
(defparameter *t-wobj* (make-array 4096 :element-type 'u32 :initial-element 0))     ; +MAX-WAIT+ a thread
(defparameter *seq* 0)
(defparameter *slice-end* 0)
(defparameter *clock-next* 0)
(defparameter *threads-made* 0)
(defparameter *threads-live* 0)
(defparameter *switches* 0)

(defun next-seq () (setq *seq* (+ *seq* 1)) *seq*)
(defmacro tcpu (i) `(aref *cpus* ,i))
(defun thread-of-ethread (e)
  "the slot of the thread whose ETHREAD (KTHREAD) is at E, or -1"
  (declare (type u32 e))
  (if (and (>= e +ethread-base+) (< e (+ +ethread-base+ (* #x400 +max-threads+))) (= (mod (- e +ethread-base+) #x400) 0))
      (floor (- e +ethread-base+) #x400)
      -1))

;;; ---- the clock ---------------------------------------------------------------------------------------

(defun systime-now ()
  "the system time, 100 ns units (a FILETIME)"
  (+ +systime-base+ (floor (* *ticks* 10) (floor +cpu-hz+ 1000000))))

(defun clock-update ()
  "KeTickCount, KeSystemTime and KeInterruptTime from the guest's time"
  (wr32 (kdata-addr 156) (floor *ticks* +ms-ticks+))
  (wr64 (kdata-addr 154) (systime-now))
  (wr64 (kdata-addr 120) (floor (* *ticks* 10) (floor +cpu-hz+ 1000000)))
  nil)

(defun timeout-deadline (p)
  "the tick a timeout (a LARGE_INTEGER at P, 100 ns: negative relative, positive absolute; P 0 none) ends at
   -> 0 for none; at most *TICKS* when it has ended"
  (declare (type u32 p))
  (if (= p 0)
      0
      (let* ((v (rd64 p)) (rel (if (logbitp 63 v)
                                   (wrap 64 (- 0 v))
                                   (let ((now (systime-now))) (if (> v now) (- v now) 0))))
             (units (min rel #xFFFFFFFFFF)))
        (declare (type u64 v rel units))
        (if (= units 0) *ticks* (+ *ticks* (max 1 (floor (* units (floor +cpu-hz+ 1000)) 10000)))))))

;;; ---- objects -----------------------------------------------------------------------------------------

(defun obj-signaled-p (o i)
  "dispatcher object O can satisfy a wait of thread I"
  (declare (type u32 o i))
  (let ((ty (rd8 o)) (st (sext 32 (rd32 (+ o 4)))))
    (if (= ty +ko-mutant+)
        (or (> st 0) (= (rd32 (+ o #x18)) (ethread-of i)))
        (> st 0))))

(defun obj-consume (o i)
  "the wait of thread I took object O"
  (declare (type u32 o i))
  (let ((ty (rd8 o)))
    (cond ((or (= ty +ko-event-sync+) (= ty +ko-timer-sync+)) (wr32 (+ o 4) 0))
          ((= ty +ko-semaphore+) (wr32 (+ o 4) (- (rd32 (+ o 4)) 1)))
          ((= ty +ko-mutant+) (wr32 (+ o 4) (- (rd32 (+ o 4)) 1)) (wr32 (+ o #x18) (ethread-of i)))))
  nil)

(defun wait-satisfy (i)
  "thread I's wait, when its objects allow it now: taken -> the status, or -1"
  (declare (type u32 i))
  (let ((k (aref *t-wait-kind* i)) (n (aref *t-wait-n* i)) (b (* i +max-wait+)))
    (declare (type u32 n b))
    (cond ((or (= k +w-sleep+) (= k +w-idle+)) -1)
          ((= k +w-cs+)
           (let ((cs (aref *t-cs* i)))
             (if (> (sext 32 (rd32 (+ cs 4))) 0)
                 (progn (wr32 (+ cs 4) 0) (wr32 (+ cs 24) (ethread-of i)) (wr32 (+ cs 20) 1) 0)
                 -1)))
          ((= (aref *t-wait-all* i) 1)
           (if (dotimes (j n t) (unless (obj-signaled-p (aref *t-wobj* (+ b j)) i) (return nil)))
               (progn (dotimes (j n) (obj-consume (aref *t-wobj* (+ b j)) i)) 0)
               -1))
          (t (dotimes (j n -1)
               (when (obj-signaled-p (aref *t-wobj* (+ b j)) i)
                 (obj-consume (aref *t-wobj* (+ b j)) i)
                 (return j)))))))

(defun thread-wake (i status)
  "thread I ready again, its call's EAX STATUS"
  (declare (type u32 i status))
  (setf (aref *t-state* i) +t-ready+ (aref *t-seq* i) (next-seq) (aref *t-wake-at* i) 0
        (gr (tcpu i) 0) status)
  (setq *k-resched* 1)
  nil)

(defun wake-check ()
  "every waiting thread whose objects now allow it, by priority, then by the time it began to wait"
  (let ((go t))
    (loop while go do
      (setq go nil)
      (let ((best -1))
        (declare (type (signed-byte 32) best))
        (dotimes (i +max-threads+)
          (when (and (= (aref *t-state* i) +t-wait+) (/= (aref *t-wait-kind* i) +w-sleep+)
                     (/= (aref *t-wait-kind* i) +w-idle+))
            (let ((r (wait-satisfy i)))
              (declare (type (signed-byte 32) r))
              (when (>= r 0)
                (thread-wake i r)
                (setq go t))))))))
  nil)

(defun thread-block (i kind deadline)
  "thread I waits (KIND) until its objects or DEADLINE (a tick, 0 none)"
  (declare (type u32 i) (type u8 kind) (type u64 deadline))
  (setf (aref *t-state* i) +t-wait+ (aref *t-wait-kind* i) kind (aref *t-wake-at* i) deadline
        (aref *t-seq* i) (next-seq))
  (setq *k-resched* 1)
  nil)

(defun wait-objects (i objs n all deadline-p)
  "thread I waits on the N object addresses at OBJS (guest words; N 1 and OBJS 0: the object in
   *T-WOBJ* already), all of them when ALL is 1, the timeout at DEADLINE-P -> the status now; the thread
   blocks when it must wait"
  (declare (type u32 i objs n all deadline-p))
  (let ((b (* i +max-wait+)))
    (unless (= objs 0)
      (dotimes (j n) (setf (aref *t-wobj* (+ b j)) (rd32 (+ objs (* 4 j)))))))
  (setf (aref *t-wait-n* i) n (aref *t-wait-all* i) all (aref *t-wait-kind* i) +w-objects+)
  (let ((r (wait-satisfy i)))
    (declare (type (signed-byte 32) r))
    (if (>= r 0)
        r
        (let ((d (timeout-deadline deadline-p)))
          (declare (type u64 d))
          (if (and (/= deadline-p 0) (<= d *ticks*))
              +status-timeout+
              (progn (thread-block i +w-objects+ d) +status-timeout+))))))

;;; ---- making and ending threads -----------------------------------------------------------------------

(defun thread-free-slot ()
  (dotimes (i +dpc-thread+ -1)
    (when (or (= (aref *t-state* i) +t-free+) (= (aref *t-state* i) +t-dead+))
      (when (= (aref *t-state* i) +t-dead+)
        ;; a dead thread's slot is taken again only when no handle names it
        (unless (= (aref *t-handle* i) 0) (return-from thread-free-slot -1)))
      (return i))))

(defun thread-make (i entry stack-size tls-size prio)
  "thread I at ENTRY with a stack of STACK-SIZE bytes below TLS-SIZE bytes of TLS -> T, or NIL when RAM
   has no room. Its KPCR, KTHREAD and TLS area (zeros) made; its stack empty (the caller pushes).
   The TLS area is right below the stack's base (KPCR NtTib.StackBase, FS:4), and KTHREAD's TlsData
   (28h) is its start, StackBase - TLS-SIZE: the XAPI's thread startup writes there the address of its
   TLS block (TlsData + 4) and copies the XBE's template after it, and the XBE's TLS index is
   -(TLS-SIZE / 4), so that [FS:4 + 4 * index] is that address (Mafia's XAPI 5849 writes the index
   -37 and gives TlsDataSize 94h, read from its code)"
  (declare (type u32 i entry stack-size tls-size prio))
  (let* ((area (* 16 (ceiling tls-size 16)))
         (bytes (* +page+ (ceiling (+ (max stack-size #x4000) area) +page+)))
         (first (phys-alloc (floor bytes +page+) 0 (- +kernel-phys+ 1) 1 1)))
    (declare (type u32 area bytes first))
    (when (= first +no-page+) (return-from thread-make nil))
    (let* ((slot (al-add first (floor bytes +page+) +al-system+)) (lo (* first +page+)) (top (+ lo bytes))
           (base (- top (- area tls-size))) (tlsdata (- base tls-size))
           (pcr (kpcr-of i)) (th (ethread-of i)) (c (tcpu i)))
      (declare (type u32 lo top tlsdata base pcr th))
      (setf (aref *t-alloc* i) slot (aref *t-stack* i) lo (aref *t-stack-size* i) bytes (aref *t-tls* i) tlsdata)
      (mem-zero lo bytes)
      ;; the KPCR
      (mem-zero pcr #x400)
      (wr32 pcr #xFFFFFFFF) (wr32 (+ pcr 4) base) (wr32 (+ pcr 8) lo) (wr32 (+ pcr #x18) pcr)
      (wr32 (+ pcr #x1C) pcr) (wr32 (+ pcr #x20) (+ pcr #x28)) (wr32 (+ pcr #x28) th)
      ;; the KTHREAD: a thread object, not signaled until it ends; its stack and TLS
      (mem-zero th #x400)
      (wr8 th +ko-thread+) (wr8 (+ th 2) 4)
      (wr32 (+ th 8) (+ th 8)) (wr32 (+ th 12) (+ th 8))
      (wr32 (+ th #x1C) base) (wr32 (+ th #x20) lo) (wr32 (+ th #x28) tlsdata) (wr8 (+ th #x32) prio)
      ;; the CPU
      (dotimes (r 8) (setf (gr c r) 0))
      (setf (gr c 4) tlsdata (i386-eip c) entry (i386-eflags c) #x202 (i386-fsbase c) pcr (i386-gsbase c) 0
            (i386-fault c) 0)
      (setf (aref *t-state* i) +t-ready+ (aref *t-prio* i) prio (aref *t-seq* i) (next-seq) (aref *t-wake-at* i) 0
            (aref *t-handle* i) 0)
      (setq *threads-made* (+ *threads-made* 1) *threads-live* (+ *threads-live* 1))
      t)))

(defun thread-push (i v)
  (declare (type u32 i v))
  (let ((c (tcpu i)))
    (setf (gr c 4) (- (gr c 4) 4))
    (wr32 (gr c 4) v))
  nil)

(defun thread-end (i status)
  "thread I ends with STATUS: its object signaled, its waiters woken, its stack free"
  (declare (type u32 i status))
  (let ((th (ethread-of i)))
    (wr32 (+ th 4) 1)
    (setf (aref *t-state* i) +t-dead+)
    (setf (gr (tcpu i) 0) status)
    (when (>= (aref *t-alloc* i) 0) (al-free (aref *t-alloc* i)) (setf (aref *t-alloc* i) -1))
    (setq *threads-live* (- *threads-live* 1) *k-resched* 1)
    (wake-check))
  nil)

;;; ---- the scheduler -----------------------------------------------------------------------------------

(defun sched-rank (i)
  "among threads of one priority the lowest rank runs: the current one while its quantum lasts, then the
   one ready longest"
  (declare (type u32 i))
  (if (and (= i *cur*) (< *ticks* *slice-end*)) 0 (aref *t-seq* i)))

(defun schedule ()
  "the thread to run: the highest priority ready, the current one for its quantum among equals; a current
   thread at DISPATCH_LEVEL or above (its KPCR's IRQL) keeps the CPU"
  (when (and (= (aref *t-state* *cur*) +t-ready+) (>= (rd8 (+ (kpcr-of *cur*) #x24)) 2))
    (setq *cpu-idle* 0)
    (next-event)
    (return-from schedule nil))
  (let ((best -1) (bp 0))
    (declare (type (signed-byte 32) best) (type u32 bp))
    (dotimes (i +max-threads+)
      (when (= (aref *t-state* i) +t-ready+)
        (let ((p (aref *t-prio* i)))
          (when (or (< best 0) (> p bp) (and (= p bp) (< (sched-rank i) (sched-rank best))))
            (setq best i bp p)))))
    (if (< best 0)
        (setq *cpu-idle* 1)
        (progn
          (setq *cpu-idle* 0)
          (unless (= best *cur*) (setq *switches* (+ *switches* 1)))
          (when (or (/= best *cur*) (>= *ticks* *slice-end*))
            (setq *slice-end* (+ *ticks* +quantum+)))
          (setq *cur* best)))
    (next-event))
  nil)

(defun next-event ()
  "*EVENT-AT*: the earliest of the clock's millisecond, the quantum's end, a deadline, a timer"
  (let ((at *clock-next*))
    (declare (type u64 at))
    (when (= *cpu-idle* 0) (setq at (min at *slice-end*)))
    (dotimes (i +max-threads+)
      (when (and (= (aref *t-state* i) +t-wait+) (/= (aref *t-wake-at* i) 0))
        (setq at (min at (aref *t-wake-at* i)))))
    (setq at (min at (timers-next)))
    (setq *event-at* at))
  nil)

(defun hle-tick ()
  "the time reached *EVENT-AT*: the clock, the deadlines, the timers, the quantum"
  (when (>= *ticks* *clock-next*)
    (clock-update)
    (setq *clock-next* (+ *ticks* +ms-ticks+)))
  (dotimes (i +max-threads+)
    (when (and (= (aref *t-state* i) +t-wait+) (/= (aref *t-wake-at* i) 0) (<= (aref *t-wake-at* i) *ticks*))
      (thread-wake i (if (= (aref *t-wait-kind* i) +w-sleep+) +ok+ +status-timeout+))))
  (timers-due)
  (when (and (= *cpu-idle* 0) (>= *ticks* *slice-end*))
    ;; the quantum ended: the current thread goes behind the others of its priority
    (setf (aref *t-seq* *cur*) (next-seq)))
  (schedule)
  nil)

;;; ---- timers ------------------------------------------------------------------------------------------
;;; A set timer (KeSetTimer, KeSetTimerEx) is a slot here: its KTIMER [NXDK] (a dispatcher header, the
;;; due time at 10h, the DPC at 20h, the period at 24h), its due tick, its period in ticks, its DPC. At
;;; its due tick it is signaled, its waiters wake, its DPC is queued, and a periodic one is set again.

(defconstant +timers+ 64)
(declaim (type (simple-array u32 (64)) *tm-obj* *tm-dpc*) (type (simple-array u64 (64)) *tm-due* *tm-period*)
         (type u64 *timers-fired*))
(defparameter *tm-obj* (make-array 64 :element-type 'u32 :initial-element 0))      ; 0: a free slot
(defparameter *tm-dpc* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *tm-due* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *tm-period* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *timers-fired* 0)

(defun timer-slot (o)
  "the slot of the set timer O, or -1"
  (declare (type u32 o))
  (dotimes (i +timers+ -1) (when (= (aref *tm-obj* i) o) (return i))))

(defun timer-cancel (o)
  "timer O no longer set -> 1 when it was"
  (declare (type u32 o))
  (let ((s (timer-slot o)))
    (declare (type (signed-byte 32) s))
    (if (< s 0) 0 (progn (setf (aref *tm-obj* s) 0) 1))))

(defun timer-set (o deadline period-ms dpc)
  "timer O due at the tick DEADLINE, again each PERIOD-MS ms (0: once), queueing DPC (0: none) -> 1 when
   it was set already, 0 when not; -1 when the table is full"
  (declare (type u32 o period-ms dpc) (type u64 deadline))
  (let ((was (timer-cancel o)) (s (timer-slot 0)))
    (declare (type (signed-byte 32) s))
    (wr32 (+ o 4) 0)
    (when (< s 0) (return-from timer-set -1))
    (setf (aref *tm-obj* s) o (aref *tm-due* s) (max deadline (+ *ticks* 1))
          (aref *tm-period* s) (* period-ms +ms-ticks+) (aref *tm-dpc* s) dpc)
    was))

(defun timers-next ()
  (let ((at #xFFFFFFFFFFFFFFFF))
    (declare (type u64 at))
    (dotimes (i +timers+ at)
      (unless (= (aref *tm-obj* i) 0) (setq at (min at (aref *tm-due* i)))))))

(defun timers-due ()
  (dotimes (i +timers+)
    (let ((o (aref *tm-obj* i)))
      (when (and (/= o 0) (<= (aref *tm-due* i) *ticks*))
        (setq *timers-fired* (+ *timers-fired* 1))
        (wr32 (+ o 4) 1)
        (if (= (aref *tm-period* i) 0)
            (setf (aref *tm-obj* i) 0)
            (setf (aref *tm-due* i) (+ (aref *tm-due* i) (aref *tm-period* i))))
        (unless (= (aref *tm-dpc* i) 0) (dpc-queue (aref *tm-dpc* i) 0 0))
        (wake-check))))
  nil)

;;; ---- DPCs ----------------------------------------------------------------------------------------------
;;; A KDPC [NXDK]: Type (16 bits) at 0, Inserted at 2, the list entry at 4, DeferredRoutine at 0Ch,
;;; DeferredContext at 10h, SystemArgument1 and 2 at 14h and 18h. A queued DPC runs on the DPC thread,
;;; which is above every other: its routine is called (stdcall: the DPC, its context, its two arguments)
;;; with the return address the trap +TRAP-DPC-DONE+, which takes the next.

(defconstant +dpcs+ 64)
(declaim (type (simple-array u32 (64)) *dpc-q*) (type u32 *dpc-n* *dpc-top*) (type u64 *dpcs-run*))
(defparameter *dpc-q* (make-array 64 :element-type 'u32 :initial-element 0))
(defparameter *dpc-n* 0)
(defparameter *dpc-top* 0)            ; the DPC thread's stack top
(defparameter *dpcs-run* 0)

(defun dpc-start-next ()
  "the DPC thread runs the next queued DPC, or waits for one"
  (let ((i +dpc-thread+))
    (if (= *dpc-n* 0)
        (progn (setf (aref *t-state* i) +t-wait+ (aref *t-wait-kind* i) +w-idle+ (aref *t-wake-at* i) 0)
               (setq *k-resched* 1))
        (let ((d (aref *dpc-q* 0)) (c (tcpu i)))
          (dotimes (k (- *dpc-n* 1)) (setf (aref *dpc-q* k) (aref *dpc-q* (+ k 1))))
          (setq *dpc-n* (- *dpc-n* 1) *dpcs-run* (+ *dpcs-run* 1))
          (wr8 (+ d 2) 0)
          (setf (gr c 4) *dpc-top*)
          (thread-push i (rd32 (+ d #x18))) (thread-push i (rd32 (+ d #x14))) (thread-push i (rd32 (+ d #x10)))
          (thread-push i d) (thread-push i (+ +trap-base+ (* 4 +trap-dpc-done+)))
          (setf (i386-eip c) (rd32 (+ d #xC)))
          (setf (aref *t-state* i) +t-ready+ (aref *t-seq* i) (next-seq))
          (setq *k-resched* 1))))
  nil)

(defun dpc-queue (d a1 a2)
  "DPC D queued with its arguments A1, A2 -> 1, or 0 when it is queued already (or the queue is full)"
  (declare (type u32 d a1 a2))
  (if (or (/= (rd8 (+ d 2)) 0) (>= *dpc-n* +dpcs+))
      0
      (progn
        (wr8 (+ d 2) 1)
        (unless (and (= a1 0) (= a2 0)) (wr32 (+ d #x14) a1) (wr32 (+ d #x18) a2))
        (setf (aref *dpc-q* *dpc-n*) d)
        (setq *dpc-n* (+ *dpc-n* 1))
        (when (and (= (aref *t-state* +dpc-thread+) +t-wait+) (= (aref *t-wait-kind* +dpc-thread+) +w-idle+))
          (dpc-start-next))
        1)))

(defun dpc-remove (d)
  "DPC D out of the queue -> 1 when it was in it"
  (declare (type u32 d))
  (dotimes (k *dpc-n* 0)
    (when (= (aref *dpc-q* k) d)
      (dotimes (j (- *dpc-n* 1 k)) (setf (aref *dpc-q* (+ k j)) (aref *dpc-q* (+ k j 1))))
      (setq *dpc-n* (- *dpc-n* 1))
      (wr8 (+ d 2) 0)
      (return 1))))

;;; ---- the kernel's own traps and the boot ---------------------------------------------------------------

(defun kernel-own-trap (c n)
  "trap N that is no export: a thread's routine returned, a DPC's did; else refused"
  (declare (type i386 c) (type u32 n))
  (cond ((= n +trap-thread-end+) (setq *k-no-return* 1) (thread-end *cur* (gr c 0)))
        ((= n +trap-dpc-done+) (setq *k-no-return* 1) (unless (isr-next) (dpc-start-next)) (setq *k-resched* 1))
        ((= n +trap-isr-done+) (setq *k-no-return* 1) (isr-done) (unless (isr-next) (dpc-start-next))
         (setq *k-resched* 1))
        (t (kernel-refuse c n)))
  nil)

(defun kernel-reset ()
  (dotimes (i +max-threads+)
    (setf (aref *t-state* i) +t-free+ (aref *t-alloc* i) -1 (aref *t-handle* i) 0))
  (dotimes (i +timers+) (setf (aref *tm-obj* i) 0))
  (irq-reset)
  (setq *dpc-n* 0 *seq* 0 *threads-made* 0 *threads-live* 0 *switches* 0 *timers-fired* 0 *dpcs-run* 0
        *clock-next* 0 *slice-end* +quantum+)
  nil)

(defun hle-boot ()
  "the kernel's state, the data exports, the main thread at the XBE's entry, the DPC thread"
  (kernel-reset)
  (kdata-init)
  (pool-init)
  (handles-reset)
  (io-reset)
  (mem-zero +kpcr-base+ #x20000)
  ;; the first thread's TLS as the XAPI makes its threads' (thread-make): the address of the block, then
  ;; the XBE's template and its zero fill; the index -(the area / 4) *(unverified: the kernel's own first
  ;; thread)*
  (let ((tls (* 4 (ceiling (+ 4 (- *xbe-tls-end* *xbe-tls-start*) *xbe-tls-zero*) 4))))
    (declare (type u32 tls))
    (unless (thread-make 0 *xbe-entry* (max *xbe-stack* #x10000) tls +base-priority+)
      (say 0 "kernel: no room in RAM for the main thread's stack")
      (cpu-stop 1)
      (return-from hle-boot nil))
    (let ((td (aref *t-tls* 0)))
      (wr32 td (+ td 4))
      (dotimes (k (- *xbe-tls-end* *xbe-tls-start*)) (wr8 (+ td 4 k) (rd8 (+ *xbe-tls-start* k)))))
    (unless (= *xbe-tls-index* 0) (wr32 *xbe-tls-index* (- #x100000000 (floor tls 4))))
    (thread-push 0 (+ +trap-base+ (* 4 +trap-thread-end+))))
  (if (thread-make +dpc-thread+ 0 #x4000 0 32)
      (progn (setq *dpc-top* (gr (tcpu +dpc-thread+) 4) *threads-made* (- *threads-made* 1)
                   *threads-live* (- *threads-live* 1))
             (setf (aref *t-state* +dpc-thread+) +t-wait+ (aref *t-wait-kind* +dpc-thread+) +w-idle+))
      (progn (say 0 "kernel: no room in RAM for the DPC thread's stack") (cpu-stop 1)))
  (setq *cur* 0)
  (clock-update)
  (setq *clock-next* +ms-ticks+)
  (schedule)
  nil)
