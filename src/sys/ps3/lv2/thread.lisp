;;;; thread.lisp - PPU threads: the LV2 thread table, the virtual clock, blocking and waking.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; LV2 knows each PPU thread by a slot of this table (thread id
;;;; 0x01000000 + slot; slot 0 is the process's main thread). A slot holds
;;;; the thread's architected state (a ppu struct of *THR-CPU*) and what
;;;; LV2 keeps about it, as parallel arrays: state, priority, entry, stack,
;;;; TLS, join state, exit value, and the wait record of a blocked thread.
;;;;
;;;; Blocking: a syscall or HLE body running in thread *THR-CURRENT* that
;;;; must wait calls (sched-block slot kind obj timeout) and returns any
;;;; value: the wrapper stores it in r3 and the instruction completes, so
;;;; the thread resumes after the call. Whoever ends the wait calls
;;;; (sched-wake slot result), which stores the real result in that
;;;; thread's r3 (and whatever else the wait returns, for example the event
;;;; of sys_event_queue_receive in r4..r7) and makes it ready again. A
;;;; wait is KIND (WAIT-...) on OBJ (an object slot, a thread slot) with up
;;;; to three words of context (WARG0..2) and a deadline on the virtual
;;;; clock. The run loop (sched.lisp) ends the slice when *SCHED-SWITCH*
;;;; is set.
;;;;
;;;; The virtual clock counts microseconds: one per *CLOCK-IPUS*
;;;; instructions run by any thread, plus the time skipped while every
;;;; thread slept (the clock jumps to the next deadline). It is what LV2
;;;; reports as system time and what timeouts, sleeps and timers use.

(in-package :sys.ps3.lv2)

;;; ---- synchronization attributes shared by every LV2 object ------------------------

(defconstant sys_sync_fifo 1)
(defconstant sys_sync_priority 2)
(defconstant sys_sync_priority_inherit 3)
(defconstant sys_sync_retry 4)
(defconstant sys_sync_attr_protocol_mask #xF)
(defconstant sys_sync_recursive #x10)
(defconstant sys_sync_not_recursive #x20)

;;; ---- the table ------------------------------------------------------------------------

(defconstant ppu-thread-max 64)
(defconstant ppu-thread-id-base #x01000000)
(defconstant ppu-prio-min 0)              ; highest priority a user thread may have
(defconstant ppu-prio-max 3071)           ; lowest

(defconstant thread-free 0)
(defconstant thread-created 1)            ; created, not started
(defconstant thread-ready 2)              ; runnable (or running)
(defconstant thread-waiting 3)            ; blocked, see the wait record
(defconstant thread-zombie 4)             ; exited, joinable, not joined yet

(defconstant join-joinable 0)
(defconstant join-detached 1)
(defconstant join-interrupt 2)            ; an interrupt thread (never started here)

;; what a waiting thread waits for (*THR-WAIT*), and on what (*THR-WOBJ*)
(defconstant wait-none 0)
(defconstant wait-sleep 1)                ; sys_timer_usleep: the deadline
(defconstant wait-join 2)                 ; thread slot WOBJ to exit; WARG0 = vptr
(defconstant wait-mutex 3)                ; mutex object; WARG1 lock count, WARG2 result
(defconstant wait-lwmutex 4)              ; lwmutex object; WARG0 1 = sysPrxForUser
                                          ; (owner set on wake), WARG1/2 as mutex
(defconstant wait-cond 5)                 ; cond object; WARG1 lock count to restore
(defconstant wait-lwcond 6)               ; lwcond object; WARG1 as cond
(defconstant wait-sema 7)
(defconstant wait-rlock 8)                ; rwlock object, as a reader
(defconstant wait-wlock 9)                ; as a writer
(defconstant wait-eflag 10)               ; WARG0 bit pattern, WARG1 mode, WARG2 result ptr
(defconstant wait-equeue 11)
(defconstant wait-retry 12)                ; an HLE call to make again (HLE-RETRY): guest object WOBJ

(defconstant no-deadline #xFFFFFFFFFFFFFFFF)

(declaim (type (simple-array ppu (64)) *thr-cpu*)
         (type (simple-array (unsigned-byte 8) (64)) *thr-state* *thr-join* *thr-fresh* *thr-wait*
               *thr-mark* *thr-atexit*)
         (type (simple-array (unsigned-byte 32) (64)) *thr-entry* *thr-tls* *thr-stack*
               *thr-stack-size* *thr-wobj*)
         (type (simple-array (unsigned-byte 64) (64)) *thr-arg* *thr-arg2* *thr-exit* *thr-deadline*
               *thr-seq* *thr-stamp* *thr-warg0* *thr-warg1* *thr-warg2*)
         (type (simple-array (signed-byte 32) (64)) *thr-prio*)
         (type (unsigned-byte 32) *thr-current* *thr-names* *thr-created*)
         (type (unsigned-byte 64) *sched-seq*)
         (type (unsigned-byte 8) *sched-switch* *sched-adopt* *sched-log*))

(defparameter *thr-cpu* (let ((v (make-array 64))) (dotimes (i 64 v) (setf (aref v i) (make-ppu)))))
(defparameter *thr-state* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-join* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-fresh* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-wait* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-mark* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-atexit* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-entry* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-tls* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-stack* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-stack-size* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-wobj* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-arg* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-arg2* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-exit* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-deadline* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-seq* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-stamp* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-warg0* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-warg1* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-warg2* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-prio* (make-array 64 :element-type '(signed-byte 32) :initial-element 0))
(defparameter *thr-current* 0)   ; the slot of the running thread
(defparameter *thr-names* 0)     ; guest block of 64 thread names, 32 bytes each (0: none yet)
(defparameter *thr-created* 0)   ; threads created since the reset (the main thread counts)
(defparameter *sched-seq* 0)     ; blocking order, for FIFO wake-ups
(defparameter *sched-switch* 0)  ; 1: end the running thread's slice
(defparameter *sched-adopt* 0)   ; 1: sched-run copies the loader's ppu into slot 0
(defparameter *sched-log* 0)     ; 1: log thread events and each run

(defconstant thread-name-size 32)

;; the ppu struct of thread SLOT
(defmacro thr-cpu (slot) `(aref *thr-cpu* ,slot))

;;; ---- the virtual clock ------------------------------------------------------------------

(declaim (type (unsigned-byte 64) *sched-steps* *clock-skip* *clock-epoch*)
         (type (unsigned-byte 32) *clock-ipus*))
(defparameter *sched-steps* 0)   ; instructions run by every thread since the reset
(defparameter *clock-skip* 0)    ; microseconds skipped while every thread slept
(defparameter *clock-ipus* 100)  ; instructions per microsecond of guest time
(defparameter *clock-epoch* 0)   ; the Unix time (usec) at the reset

(defun clock-now ()
  "the virtual clock: microseconds since the reset"
  (wrap 64 (+ *clock-skip* (floor *sched-steps* *clock-ipus*))))

(defun clock-advance-to (when)
  "let the clock jump forward to WHEN (nothing ran meanwhile)"
  (declare (type (unsigned-byte 64) when))
  (let ((now (clock-now)))
    (when (> when now)
      (setq *clock-skip* (wrap 64 (+ *clock-skip* (- when now)))))))

(defun clock-deadline (timeout)
  "the deadline of a wait of TIMEOUT microseconds from now; 0 waits forever"
  (declare (type (unsigned-byte 64) timeout))
  (if (= timeout 0) no-deadline (min no-deadline (+ (clock-now) timeout))))

(defun clock-reset ()
  (setq *sched-steps* 0 *clock-skip* 0 *clock-epoch* (host-time-usec 1)))

;;; ---- slots and ids -----------------------------------------------------------------------

(defun ppu-thread-reset ()
  (dotimes (i ppu-thread-max)
    (setf (aref *thr-state* i) thread-free (aref *thr-join* i) join-joinable (aref *thr-fresh* i) 0
          (aref *thr-wait* i) wait-none (aref *thr-mark* i) 0 (aref *thr-atexit* i) 0
          (aref *thr-entry* i) 0 (aref *thr-tls* i) 0 (aref *thr-stack* i) 0
          (aref *thr-stack-size* i) 0 (aref *thr-wobj* i) 0 (aref *thr-arg* i) 0
          (aref *thr-arg2* i) 0 (aref *thr-exit* i) 0 (aref *thr-deadline* i) no-deadline
          (aref *thr-seq* i) 0 (aref *thr-stamp* i) 0 (aref *thr-warg0* i) 0
          (aref *thr-warg1* i) 0 (aref *thr-warg2* i) 0 (aref *thr-prio* i) 0))
  (setq *thr-current* 0 *thr-names* 0 *thr-created* 0 *sched-seq* 0 *sched-switch* 0 *sched-adopt* 0)
  (clock-reset))

(defun ppu-thread-slot (tid)
  "the table slot of thread id TID, or PPU-THREAD-MAX when there is none"
  (declare (type (unsigned-byte 64) tid))
  (if (and (>= tid ppu-thread-id-base) (< (- tid ppu-thread-id-base) ppu-thread-max)
           (/= (aref *thr-state* (- tid ppu-thread-id-base)) thread-free))
      (- tid ppu-thread-id-base)
      ppu-thread-max))

(defun ppu-thread-free-slot ()
  "a free slot, or PPU-THREAD-MAX"
  (dotimes (i ppu-thread-max ppu-thread-max)
    (when (= (aref *thr-state* i) thread-free) (return i))))

(defun ppu-thread-id (slot)
  (declare (type (unsigned-byte 32) slot))
  (+ ppu-thread-id-base slot))

(defun ppu-thread-current-id ()
  (ppu-thread-id *thr-current*))

(defun thread-name-address (slot)
  "the 32-byte name buffer of SLOT (allocated with the first thread)"
  (declare (type (unsigned-byte 32) slot))
  (when (= *thr-names* 0)
    (setq *thr-names* (hle-alloc (* ppu-thread-max thread-name-size) 16)))
  (if (= *thr-names* 0) 0 (+ *thr-names* (* slot thread-name-size))))

(defun thread-set-name (slot name)
  "copy the NUL-terminated guest string NAME (at most 27 characters) as SLOT's name"
  (declare (type (unsigned-byte 32) slot name))
  (let ((buf (thread-name-address slot)))
    (when (/= buf 0)
      (guest-fill buf thread-name-size 0)
      (when (/= name 0)
        (guest-copy buf name (guest-strnlen name 27))))))

(defun thread-log (slot what)
  "with *SCHED-LOG*: 'sched: thread ID NAME <what>'"
  (declare (type (unsigned-byte 32) slot))
  (when (/= *sched-log* 0)
    (let ((buf (thread-name-address slot)))
      (host-write-string "sched: thread ")
      (host-write-hex (ppu-thread-id slot) 8)
      (host-write-string " '")
      (when (/= buf 0) (host-tty-write 0 buf (guest-strnlen buf thread-name-size)))
      (host-write-string "' ")
      (host-write-string what)
      (host-write-string " prio ")
      (host-write-dec (aref *thr-prio* slot))
      (host-write-string " at ")
      (host-write-udec (clock-now))
      (host-write-string " us")
      (host-newline))))

(defun hle-init-main-thread (entry stack stack-size prio)
  "Enter the process's main thread (slot 0) as the running thread. The
   loader calls this with the main thread's entry OPD and stack, then sets
   up the registers in its own ppu; the first sched-run adopts them."
  (declare (type (unsigned-byte 32) entry stack stack-size) (type (signed-byte 32) prio))
  (ppu-thread-reset)
  (setf (aref *thr-state* 0) thread-ready (aref *thr-entry* 0) entry
        (aref *thr-stack* 0) stack (aref *thr-stack-size* 0) stack-size
        (aref *thr-prio* 0) prio (aref *thr-join* 0) join-detached)
  (setq *thr-created* 1 *sched-adopt* 1)
  (ppu-thread-current-id))

(defun ppu-thread-setup-cpu (cpu slot exit-lr)
  "The initial registers of the thread in SLOT, as LV2 starts a thread: PC
   and r2 from the entry OPD, r3/r4 the arguments, r1 0x70 below the stack
   top, r13 the TLS pointer; returning from the entry function goes to
   EXIT-LR (the sys_ppu_thread_exit thunk)."
  (declare (type ppu cpu) (type (unsigned-byte 32) slot exit-lr))
  (let ((opd (aref *thr-entry* slot)))
    (dotimes (i 32)
      (setf (aref (ppu-gpr cpu) i) 0 (aref (ppu-fpr cpu) i) 0 (aref (ppu-vr cpu) i) 0))
    (setf (ppu-cr cpu) 0 (ppu-ctr cpu) 0 (ppu-xer cpu) 0 (ppu-fpscr cpu) 0 (ppu-vscr cpu) #x10000
          (ppu-reserve-valid cpu) 0 (ppu-exc cpu) 0
          (ppu-pc cpu) (mem-read 32 opd)
          (ppu-npc cpu) (mem-read 32 opd)
          (aref (ppu-gpr cpu) 2) (mem-read 32 (+ opd 4))
          (aref (ppu-gpr cpu) 3) (aref *thr-arg* slot)
          (aref (ppu-gpr cpu) 4) (aref *thr-arg2* slot)
          (aref (ppu-gpr cpu) 13) (aref *thr-tls* slot)
          (aref (ppu-gpr cpu) 1) (- (+ (aref *thr-stack* slot) (aref *thr-stack-size* slot)) #x70)
          (ppu-lr cpu) exit-lr)
    nil))

;;; ---- blocking and waking ---------------------------------------------------------------------

(defun sched-block (slot kind obj timeout)
  "Thread SLOT waits for KIND on OBJ, for at most TIMEOUT microseconds (0:
   forever). The context words WARG0..2 are cleared; the caller sets them."
  (declare (type (unsigned-byte 32) slot obj) (type (unsigned-byte 8) kind) (type (unsigned-byte 64) timeout))
  (setq *sched-seq* (+ *sched-seq* 1))
  (setf (aref *thr-state* slot) thread-waiting
        (aref *thr-wait* slot) kind
        (aref *thr-wobj* slot) obj
        (aref *thr-deadline* slot) (clock-deadline timeout)
        (aref *thr-seq* slot) *sched-seq*
        (aref *thr-warg0* slot) 0 (aref *thr-warg1* slot) 0 (aref *thr-warg2* slot) 0)
  (when (= slot *thr-current*) (setq *sched-switch* 1))
  nil)

;; The running thread waits by calling the HLE function (or syscall) again;
;; see abi.lisp. Until then it sleeps: until someone calls (HLE-RETRY-WAKE
;; OBJ) for the guest object OBJ it waits on (an unlock, a release), or
;; for at most *HLE-RETRY-USEC* of virtual time, since what it waits for
;; may change without a call (an SPU, another core's store). Spinning
;; instead would burn a slice per retry and keep the clock from jumping.
(declaim (type (unsigned-byte 64) *hle-retry-usec*))
(defparameter *hle-retry-usec* 200)

(defmacro hle-retry (cpu obj)
  `(progn (setf (ppu-npc ,cpu) (ppu-pc ,cpu))
          (sched-block *thr-current* wait-retry (wrap 32 ,obj) *hle-retry-usec*)
          (setq *sched-switch* 1 *hle-retry* 1)
          0))

(defun sched-resume (slot)
  "Thread SLOT, waiting to retry an HLE call, runs again (its registers
   untouched: they hold the call's arguments)"
  (declare (type (unsigned-byte 32) slot))
  (setf (aref *thr-state* slot) thread-ready
        (aref *thr-wait* slot) wait-none
        (aref *thr-deadline* slot) no-deadline)
  nil)

(defun hle-retry-wake (obj)
  "the guest object OBJ changed: every thread retrying a call on it runs again"
  (declare (type (unsigned-byte 32) obj))
  (dotimes (i ppu-thread-max)
    (when (and (= (aref *thr-state* i) thread-waiting) (= (aref *thr-wait* i) wait-retry)
               (= (aref *thr-wobj* i) obj))
      (sched-resume i))))

(defun sched-requeue (slot kind obj)
  "Thread SLOT, waiting, now waits for KIND on OBJ without a deadline,
   keeping its context words (a signalled condition waiter going on to
   take the mutex back)"
  (declare (type (unsigned-byte 32) slot obj) (type (unsigned-byte 8) kind))
  (setq *sched-seq* (+ *sched-seq* 1))
  (setf (aref *thr-wait* slot) kind
        (aref *thr-wobj* slot) obj
        (aref *thr-deadline* slot) no-deadline
        (aref *thr-seq* slot) *sched-seq*)
  nil)

(defun sched-wake (slot result)
  "End the wait of thread SLOT with RESULT (an s32 error code) in its r3."
  (declare (type (unsigned-byte 32) slot result))
  (setf (aref *thr-state* slot) thread-ready
        (aref *thr-wait* slot) wait-none
        (aref *thr-deadline* slot) no-deadline
        (aref (ppu-gpr (thr-cpu slot)) 3) (wrap 64 (sext 32 result)))
  ;; a woken thread of higher priority preempts the running one
  (when (< (aref *thr-prio* slot) (aref *thr-prio* *thr-current*))
    (setq *sched-switch* 1))
  nil)

(defun sched-earlier (a b fifo)
  "T when waiter A is woken before waiter B: by blocking order (FIFO = 1),
   else by priority, then blocking order"
  (declare (type (unsigned-byte 32) a b) (type (unsigned-byte 8) fifo))
  (if (or (= fifo 1) (= (aref *thr-prio* a) (aref *thr-prio* b)))
      (< (aref *thr-seq* a) (aref *thr-seq* b))
      (< (aref *thr-prio* a) (aref *thr-prio* b))))

(defun sched-waiter (kind obj protocol)
  "the thread to wake first among those waiting for KIND on OBJ and not
   marked, in the order of PROTOCOL (SYS_SYNC_FIFO or a priority one);
   PPU-THREAD-MAX when there is none"
  (declare (type (unsigned-byte 8) kind) (type (unsigned-byte 32) obj protocol))
  (let ((best ppu-thread-max) (fifo (if (= protocol sys_sync_fifo) 1 0)))
    (declare (type (unsigned-byte 32) best))
    (dotimes (i ppu-thread-max)
      (when (and (= (aref *thr-state* i) thread-waiting) (= (aref *thr-wait* i) kind)
                 (= (aref *thr-wobj* i) obj) (= (aref *thr-mark* i) 0)
                 (or (= best ppu-thread-max) (sched-earlier i best fifo)))
        (setq best i)))
    best))

(defun sched-waiters (kind obj)
  "the number of threads waiting for KIND on OBJ"
  (declare (type (unsigned-byte 8) kind) (type (unsigned-byte 32) obj))
  (let ((n 0))
    (declare (type (unsigned-byte 32) n))
    (dotimes (i ppu-thread-max)
      (when (and (= (aref *thr-state* i) thread-waiting) (= (aref *thr-wait* i) kind)
                 (= (aref *thr-wobj* i) obj))
        (setq n (+ n 1))))
    n))

(defun sched-clear-marks ()
  (dotimes (i ppu-thread-max) (setf (aref *thr-mark* i) 0)))

;;; ---- life and death ---------------------------------------------------------------------------

(defun thread-release (slot)
  "forget the exited thread SLOT: its stack goes back to the arena"
  (declare (type (unsigned-byte 32) slot))
  (arena-free *stack-arena* (aref *thr-stack* slot))
  (setf (aref *thr-state* slot) thread-free
        (aref *thr-wait* slot) wait-none
        (aref *thr-stack* slot) 0))

(defun thread-exit (slot code)
  "Thread SLOT ends with exit value CODE: a joiner gets it, a detached
   thread is forgotten, a joinable one waits as a zombie."
  (declare (type (unsigned-byte 32) slot) (type (unsigned-byte 64) code))
  (setf (aref *thr-exit* slot) code)
  (thread-log slot "exits")
  (let ((joiner (sched-waiter wait-join slot sys_sync_fifo)))
    (cond ((< joiner ppu-thread-max)
           (let ((vptr (aref *thr-warg0* joiner)))
             (when (/= vptr 0) (mem-write 64 vptr code))
             (thread-release slot)
             (sched-wake joiner (if (= vptr 0) cell_efault cell_ok))))
          ((= (aref *thr-join* slot) join-joinable)
           (setf (aref *thr-state* slot) thread-zombie (aref *thr-wait* slot) wait-none))
          (t (thread-release slot))))
  (when (= slot *thr-current*) (setq *sched-switch* 1))
  ;; a run loop without a scheduler (ldr-run) stops here
  (setq *hle-stop* hle-stop-thread)
  nil)

(defun thread-kill-all ()
  "the process ended: every thread is gone"
  (dotimes (i ppu-thread-max)
    (unless (= (aref *thr-state* i) thread-free)
      (setf (aref *thr-state* i) thread-free (aref *thr-wait* i) wait-none))))

;;; ---- PPU thread syscalls -------------------------------------------------------------------------

(define-guest-struct ppu-thread-param
  (entry u32)                      ; the entry function's OPD
  (tls u32))                       ; the thread's r13

(define-guest-struct sys-ppu-thread-stack
  (addr u32) (size u32))

(defconstant sys_ppu_thread_create_joinable 1)
(defconstant sys_ppu_thread_create_interrupt 2)

(deflv2 52 "_sys_ppu_thread_create"
    ((thread-id u32) (param u32) (arg u64) (arg2 u64) (prio s32) (stacksize u64)
     (flags u64) (threadname u32))
  (let ((slot (ppu-thread-free-slot))
        (size (max #x4000 (logand (+ (min stacksize #x10000000) #xFFF) (lognot #xFFF)))))
    (cond ((or (= param 0) (= thread-id 0) (= (guest-ref ppu-thread-param entry param) 0)) cell_efault)
          ((or (< prio ppu-prio-min) (> prio ppu-prio-max)) cell_einval)
          ((= (logand flags 3) 3) cell_eperm)
          ((= slot ppu-thread-max) cell_eagain)
          (t
           (let ((stack (arena-alloc *stack-arena* size #x1000)))
             (cond ((= stack 0) cell_enomem)
                   (t
                    (setf (aref *thr-state* slot) thread-created
                          (aref *thr-join* slot) (cond ((logtest flags sys_ppu_thread_create_interrupt) join-interrupt)
                                                       ((logtest flags sys_ppu_thread_create_joinable) join-joinable)
                                                       (t join-detached))
                          (aref *thr-fresh* slot) 0
                          (aref *thr-wait* slot) wait-none
                          (aref *thr-atexit* slot) 0
                          (aref *thr-entry* slot) (guest-ref ppu-thread-param entry param)
                          (aref *thr-tls* slot) (guest-ref ppu-thread-param tls param)
                          (aref *thr-arg* slot) arg
                          (aref *thr-arg2* slot) arg2
                          (aref *thr-prio* slot) prio
                          (aref *thr-stack* slot) stack
                          (aref *thr-stack-size* slot) size
                          (aref *thr-exit* slot) 0
                          (aref *thr-stamp* slot) 0)
                    (thread-set-name slot threadname)
                    (setq *thr-created* (+ *thr-created* 1))
                    (thread-log slot "created")
                    (mem-write 64 thread-id (ppu-thread-id slot))
                    cell_ok)))))))

(deflv2 53 "sys_ppu_thread_start" ((thread-id u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((/= (aref *thr-state* slot) thread-created) cell_ebusy)
          (t
           ;; the scheduler sets the registers up when it first runs it
           (setf (aref *thr-state* slot) thread-ready (aref *thr-fresh* slot) 1)
           (thread-log slot "started")
           (when (< (aref *thr-prio* slot) (aref *thr-prio* *thr-current*))
             (setq *sched-switch* 1))
           cell_ok))))

(deflv2 41 "_sys_ppu_thread_exit" ((errorcode u64))
  (:returns void)
  (thread-exit *thr-current* errorcode))

(deflv2 43 "sys_ppu_thread_yield" ()
  ;; the slice ends; the scheduler runs another ready thread if there is one
  (setq *sched-switch* 1)
  cell_ok)

(deflv2 44 "sys_ppu_thread_join" ((thread-id u32) (vptr u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((= slot *thr-current*) cell_edeadlk)
          ((/= (aref *thr-join* slot) join-joinable) cell_einval)
          ((> (sched-waiters wait-join slot) 0) cell_einval)    ; joined by another thread
          ((= (aref *thr-state* slot) thread-zombie)
           (thread-release slot)
           (cond ((= vptr 0) cell_efault)
                 (t (mem-write 64 vptr (aref *thr-exit* slot)) cell_ok)))
          (t
           (sched-block *thr-current* wait-join slot 0)
           (setf (aref *thr-warg0* *thr-current*) vptr)
           cell_ok))))

(deflv2 45 "sys_ppu_thread_detach" ((thread-id u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((/= (aref *thr-join* slot) join-joinable) cell_einval)
          ((> (sched-waiters wait-join slot) 0) cell_ebusy)
          ((= (aref *thr-state* slot) thread-zombie) (thread-release slot) cell_ok)
          (t (setf (aref *thr-join* slot) join-detached) cell_ok))))

(deflv2 46 "sys_ppu_thread_get_join_state" ((isjoinable u32))
  (cond ((= isjoinable 0) cell_efault)
        (t (mem-write 32 isjoinable (if (= (aref *thr-join* *thr-current*) join-detached) 0 1))
           cell_ok)))

(deflv2 47 "sys_ppu_thread_set_priority" ((thread-id u32) (prio s32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((or (< prio ppu-prio-min) (> prio ppu-prio-max)) cell_einval)
          ((= slot ppu-thread-max) cell_esrch)
          (t (setf (aref *thr-prio* slot) prio)
             (setq *sched-switch* 1)       ; the order of the ready threads may change
             cell_ok))))

(deflv2 48 "sys_ppu_thread_get_priority" ((thread-id u32) (prio u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((= prio 0) cell_efault)
          (t (mem-write 32 prio (wrap 32 (aref *thr-prio* slot))) cell_ok))))

(deflv2 49 "sys_ppu_thread_get_stack_information" ((sp u32))
  (cond ((= sp 0) cell_efault)
        (t (guest-set sys-ppu-thread-stack addr sp (aref *thr-stack* *thr-current*))
           (guest-set sys-ppu-thread-stack size sp (aref *thr-stack-size* *thr-current*))
           cell_ok)))

(deflv2 56 "sys_ppu_thread_rename" ((thread-id u32) (name u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((= name 0) cell_efault)
          (t (thread-set-name slot name) cell_ok))))

(deflv2-todo
  (50 "sys_ppu_thread_stop")
  (51 "sys_ppu_thread_restart")
  (57 "sys_ppu_thread_recover_page_fault")
  (58 "sys_ppu_thread_get_page_fault_context"))
