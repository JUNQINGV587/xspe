;;;; thread.lisp - threads: a scheduler of guest threads on the one CPU, and their synchronisation.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The guest's threads run one at a time on *CPU*: a thread's registers
;;;; are kept here while another runs. A thread runs until it blocks in a
;;;; call (a mutex another thread holds, a condition variable, a semaphore,
;;;; a join, a sleep, an event queue), yields, exits, or its time slice
;;;; ends (hle-tick, the run loop's hook, every million instructions); the
;;;; next runnable thread in index order then runs. All of it follows from
;;;; the instructions run, so a run is the same each time. The guest's
;;;; clock is the instruction count (kernel.lisp); when every thread
;;;; sleeps, it jumps to the first wake-up, or to the machine's timer (cpu.lisp's
;;;; sched-timer-next and sched-timer-due hooks: a display's vblank) when that comes first.
;;;;
;;;; Blocking. A call that must wait marks its thread blocked on (KIND
;;;; OBJECT), optionally until a time, and switches threads leaving the
;;;; thread's RIP at the call's thunk (thread-block): when the thread is
;;;; woken (thread-wake on the same KIND and OBJECT, or its time comes) it
;;;; makes the call again, which then finds what it waited for or blocks
;;;; again. A call that must remember where it was (a condition wait that
;;;; has given up its mutex) keeps a phase in its thread
;;;; (thread-phase). thread-timed-out-p says whether the time ran out.
;;;; Inside a guest-call (a module start at boot) nothing switches: a
;;;; block then fails and the call goes on as if it had been woken.
;;;;
;;;; The objects the guest names by pointer (ScePthreadMutex,
;;;; ScePthreadCond, ScePthreadRwlock, their attributes, sem_t) are
;;;; pointers to blocks of the kernel's heap, made when initialised or on
;;;; first use (FreeBSD's static initialisers are 0 to 3). A thread's
;;;; handle (ScePthread, pthread_t) is the address of its block in the
;;;; kernel's data (errno at its start). Names, NIDs, structures and error
;;;; conventions (the sce* calls return SCE_KERNEL_ERROR_ = 0x80020000 +
;;;; errno, the pthread ones the errno) as shadPS4's
;;;; src/core/libraries/kernel/threads [SHADPS4]; FreeBSD's libthr for the
;;;; POSIX behaviour (pthread_mutex_lock(3), pthread_cond_wait(3), ...).

(in-package :sys.orbis)

(defconstant +max-threads+ 57)    ; the stacks' room: 8 MiB and 56 of 1 MiB
(defconstant +thr-data+ (+ +hle-data+ #x1000))      ; a thread's block: errno at 0; 256 bytes each
(defconstant +thr-stack-first+ (+ +stack-base+ #x800000))  ; after the main thread's 8 MiB
(defconstant +thr-stack-slot+ #x100000)
(defconstant +tcb-slot+ #x10000)
(defconstant +slice+ 1000000)

;; thread states
(defconstant +thr-free+ 0)
(defconstant +thr-run+ 1)
(defconstant +thr-blocked+ 2)
(defconstant +thr-exited+ 3)

;; what a blocked thread waits for
(defconstant +wait-mutex+ 1)
(defconstant +wait-cond+ 2)
(defconstant +wait-rwlock+ 3)
(defconstant +wait-sema+ 4)
(defconstant +wait-join+ 5)
(defconstant +wait-sleep+ 6)
(defconstant +wait-equeue+ 7)
(defconstant +wait-evf+ 8)
(defconstant +wait-addr+ 10)            ; sceKernelSyncOnAddressWait: an address (+wait-net+ is 9)

(declaim (type (simple-array u64 (64)) *thr-state* *thr-wait-kind* *thr-wait-obj* *thr-wake-at* *thr-timed-out*
               *thr-phase* *thr-seq* *thr-rip* *thr-rflags* *thr-mxcsr* *thr-x87* *thr-fs* *thr-gs* *thr-entry*
               *thr-arg* *thr-ret* *thr-stack* *thr-stacksize* *thr-detached* *thr-prio* *thr-saved*)
         (type (simple-array u64 (1024)) *thr-gpr*)
         (type (simple-array (unsigned-byte 128) (1024)) *thr-xmm* *thr-ymmh*)
         (type (simple-array u64 (16384)) *thr-tsd*)
         (type u32 *cur-thread* *thr-count*) (type u64 *wait-seq* *slice-end*))
(defmacro define-thread-table (&rest names)
  `(progn ,@(mapcar (lambda (n) `(defparameter ,n (make-array 64 :element-type 'u64 :initial-element 0))) names)))
;; the main thread (0) runs from the start
(defmacro define-thread-states ()
  `(defparameter *thr-state*
     (make-array 64 :element-type 'u64 :initial-contents ',(cons +thr-run+ (make-list 63 :initial-element 0)))))
(define-thread-states)
(define-thread-table *thr-wait-kind* *thr-wait-obj* *thr-wake-at* *thr-timed-out* *thr-phase* *thr-seq*
  *thr-rip* *thr-rflags* *thr-mxcsr* *thr-x87* *thr-fs* *thr-gs* *thr-entry* *thr-arg* *thr-ret* *thr-stack*
  *thr-stacksize* *thr-detached* *thr-prio* *thr-saved*)
(defparameter *thr-gpr* (make-array 1024 :element-type 'u64 :initial-element 0))
(defparameter *thr-xmm* (make-array 1024 :element-type '(unsigned-byte 128) :initial-element 0))
(defparameter *thr-ymmh* (make-array 1024 :element-type '(unsigned-byte 128) :initial-element 0))
(defparameter *thr-tsd* (make-array 16384 :element-type 'u64 :initial-element 0))   ; 256 keys a thread
(defparameter *cur-thread* 0)
(defparameter *thr-count* 1)          ; threads ever made (the main thread is 0)
(defparameter *wait-seq* 0)
(defparameter *slice-end* +slice+)

(defun thread-handle (i) (declare (type u64 i)) (+ +thr-data+ (* i 256)))
(defun thread-of-handle (h)
  "the thread of handle H, or 64"
  (declare (type u64 h))
  (if (and (>= h +thr-data+) (< h (+ +thr-data+ (* +max-threads+ 256))) (= (logand (- h +thr-data+) 255) 0))
      (floor (- h +thr-data+) 256)
      +max-threads+))
(defun errno-ea () (thread-handle *cur-thread*))
(defun thread-phase () (aref *thr-phase* *cur-thread*))
(defun set-thread-phase (p) (declare (type u64 p)) (setf (aref *thr-phase* *cur-thread*) p))
(defun thread-timed-out-p () "1 when the current thread's wait timed out" (aref *thr-timed-out* *cur-thread*))

;;; ---- switching ----------------------------------------------------------------------------------

(defun thread-save (i)
  (declare (type u32 i))
  (let ((c *cpu*))
    (dotimes (r 16)
      (setf (aref *thr-gpr* (+ (* i 16) r)) (aref (isa.x86:x86-gprs c) r)
            (aref *thr-xmm* (+ (* i 16) r)) (aref (isa.x86:x86-xmm c) r)
            (aref *thr-ymmh* (+ (* i 16) r)) (aref (isa.x86:x86-ymmh c) r)))
    (setf (aref *thr-rip* i) (isa.x86:x86-rip c) (aref *thr-rflags* i) (isa.x86:x86-rflags c)
          (aref *thr-mxcsr* i) (isa.x86:x86-mxcsr c) (aref *thr-fs* i) (isa.x86:x86-fsbase c)
          (aref *thr-gs* i) (isa.x86:x86-gsbase c)
          ;; the x87 control, status and tag words (fcw, fsw << 16, ftw << 32)
          (aref *thr-x87* i) (logior (isa.x86:x86-fcw c) (ash (isa.x86:x86-fsw c) 16) (ash (isa.x86:x86-ftw c) 32)))
    nil))

(defun thread-load (i)
  (declare (type u32 i))
  (let ((c *cpu*))
    (dotimes (r 16)
      (setf (aref (isa.x86:x86-gprs c) r) (aref *thr-gpr* (+ (* i 16) r))
            (aref (isa.x86:x86-xmm c) r) (aref *thr-xmm* (+ (* i 16) r))
            (aref (isa.x86:x86-ymmh c) r) (aref *thr-ymmh* (+ (* i 16) r))))
    (setf (isa.x86:x86-rip c) (aref *thr-rip* i) (isa.x86:x86-rflags c) (aref *thr-rflags* i)
          (isa.x86:x86-mxcsr c) (wrap 32 (aref *thr-mxcsr* i)) (isa.x86:x86-fsbase c) (aref *thr-fs* i)
          (isa.x86:x86-gsbase c) (aref *thr-gs* i)
          (isa.x86:x86-fcw c) (ldb (byte 16 0) (aref *thr-x87* i))
          (isa.x86:x86-fsw c) (ldb (byte 16 16) (aref *thr-x87* i))
          (isa.x86:x86-ftw c) (ldb (byte 16 32) (aref *thr-x87* i)))
    nil))

(defun thread-wake-sleepers ()
  "the blocked threads whose time has come: runnable, timed out"
  (dotimes (i *thr-count*)
    (when (and (= (aref *thr-state* i) +thr-blocked+) (/= (aref *thr-wake-at* i) 0)
               (<= (aref *thr-wake-at* i) *cpu-insns*))
      (setf (aref *thr-state* i) +thr-run+ (aref *thr-timed-out* i) 1 (aref *thr-wake-at* i) 0))))

(defun thread-next ()
  "the runnable thread after the current one (itself last), or 64; with none, the clock jumps to
   the first wake-up"
  (thread-wake-sleepers)
  (let ((r +max-threads+))
    (declare (type u32 r))
    (dotimes (k *thr-count*)
      (let ((i (mod (+ *cur-thread* 1 k) *thr-count*)))
        (declare (type u32 i))
        (when (and (= r +max-threads+) (= (aref *thr-state* i) +thr-run+)) (setq r i))))
    (loop while (= r +max-threads+) do
      (let ((first 0))
        (declare (type u64 first))
        (dotimes (i *thr-count*)
          (when (and (= (aref *thr-state* i) +thr-blocked+) (/= (aref *thr-wake-at* i) 0)
                     (or (= first 0) (< (aref *thr-wake-at* i) first)))
            (setq first (aref *thr-wake-at* i))))
        ;; the machine's timer (cpu.lisp's sched-timer-next: a display's vblank)
        (let ((tm (sched-timer-next)))
          (declare (type u64 tm))
          (when (and (/= tm 0) (or (= first 0) (< tm first))) (setq first tm)))
        (when (= first 0) (return))
        (progn
          (setq *cpu-insns* (max *cpu-insns* first))
          (let ((tm (sched-timer-next)))
            (declare (type u64 tm))
            (when (and (/= tm 0) (<= tm *cpu-insns*)) (sched-timer-due)))
          (thread-wake-sleepers)
          (dotimes (k *thr-count*)
            (let ((i (mod (+ *cur-thread* 1 k) *thr-count*)))
              (declare (type u32 i))
              (when (and (= r +max-threads+) (= (aref *thr-state* i) +thr-run+)) (setq r i)))))))
    r))

;;; ---- signals: exception handlers ------------------------------------------------------------------
;;; sceKernelInstallExceptionHandler(sig, handler) keeps HANDLER for SIG; sceKernelRaiseException(thread,
;;; SIGUSR1) makes it pending on that thread, waking it if it waits (its call is made again after the
;;; handler, as an interrupted call restarted: SA_RESTART, which shadPS4's install asks for). A pending
;;; signal is delivered when its thread is next switched to: its whole context is kept here (registers,
;;; RIP, flags, MXCSR, its call's phase), a Ucontext of 0x500 bytes is written below its stack's red zone
;;; with the machine context (FreeBSD's mcontext_t at 0x40: the registers, RIP at 0xE0, RSP at 0xF8),
;;; and the handler runs as handler(sig, ucontext) returning to _kit_sigreturn, which puts the context
;;; back. One signal at a time a thread; a signal raised while its handler runs waits for its end.
;;; [SHADPS4] src/core/libraries/kernel/threads/exception.cpp; FreeBSD's sys/x86/include/ucontext.h.
;;; Unity's GC (PS4Util.prx's handler) stops the world with these.

(defconstant +sigusr1+ 30)
(declaim (type (simple-array u64 (128)) *exc-handler*)
         (type (simple-array u64 (64)) *thr-sig-pending* *thr-sig-active* *sig-rip* *sig-rflags* *sig-mxcsr*
               *sig-phase*)
         (type (simple-array u64 (1024)) *sig-gpr*)
         (type (simple-array (unsigned-byte 128) (1024)) *sig-xmm* *sig-ymmh*))
(defparameter *exc-handler* (make-array 128 :element-type 'u64 :initial-element 0))
(define-thread-table *thr-sig-pending* *thr-sig-active* *sig-rip* *sig-rflags* *sig-mxcsr* *sig-phase*)
(defparameter *sig-gpr* (make-array 1024 :element-type 'u64 :initial-element 0))
(defparameter *sig-xmm* (make-array 1024 :element-type '(unsigned-byte 128) :initial-element 0))
(defparameter *sig-ymmh* (make-array 1024 :element-type '(unsigned-byte 128) :initial-element 0))

(defun sigreturn-thunk () (+ +thunk-base+ (* 16 (hle-resolve 0 (orbis-nid "_kit_sigreturn")))))

;; FreeBSD's mcontext_t order of the GPRs after mc_onstack (rdi rsi rdx rcx r8 r9 rax rbx rbp r10 .. r15),
;; as x86 register numbers
(defmacro define-mc-order () `(defparameter *mc-gpr* (make-array 15 :element-type 'u8 :initial-contents '(7 6 2 1 8 9 0 3 5 10 11 12 13 14 15))))
(declaim (type (simple-array u8 (15)) *mc-gpr*))
(define-mc-order)

(defun signal-deliver (i)
  "thread I, now loaded on the CPU, runs its pending signal's handler"
  (declare (type u32 i))
  (let* ((c *cpu*) (sig (aref *thr-sig-pending* i)) (h (aref *exc-handler* sig))
         (rsp (aref (isa.x86:x86-gprs c) 4))
         (uc (logand (- rsp 128 #x500) (lognot 15))))
    (declare (type u64 sig h rsp uc))
    (setf (aref *thr-sig-pending* i) 0)
    (when (/= h 0)
      (dotimes (r 16)
        (setf (aref *sig-gpr* (+ (* i 16) r)) (aref (isa.x86:x86-gprs c) r)
              (aref *sig-xmm* (+ (* i 16) r)) (aref (isa.x86:x86-xmm c) r)
              (aref *sig-ymmh* (+ (* i 16) r)) (aref (isa.x86:x86-ymmh c) r)))
      (setf (aref *sig-rip* i) (isa.x86:x86-rip c) (aref *sig-rflags* i) (isa.x86:x86-rflags c)
            (aref *sig-mxcsr* i) (isa.x86:x86-mxcsr c) (aref *sig-phase* i) (aref *thr-phase* i)
            (aref *thr-phase* i) 0 (aref *thr-sig-active* i) 1)
      (guest-zero (wrap 32 uc) #x500)
      (dotimes (k 15) (mem-write 64 (+ uc #x48 (* 8 k)) (aref (isa.x86:x86-gprs c) (aref *mc-gpr* k)) :le))
      (mem-write 64 (+ uc #xE0) (isa.x86:x86-rip c) :le)
      (mem-write 64 (+ uc #xF0) (isa.x86:x86-rflags c) :le)
      (mem-write 64 (+ uc #xF8) rsp :le)
      (mem-write 64 (- uc 8) (sigreturn-thunk) :le)
      (setf (aref (isa.x86:x86-gprs c) 4) (- uc 8) (aref (isa.x86:x86-gprs c) 7) sig
            (aref (isa.x86:x86-gprs c) 6) uc (isa.x86:x86-rip c) h)
      (say 2 "kernel: thread " (udec i) " runs the handler of signal " (udec sig)))
    nil))

(defhle "kit" "_kit_sigreturn" ()
  (let ((c *cpu*) (i *cur-thread*))
    (dotimes (r 16)
      (setf (aref (isa.x86:x86-gprs c) r) (aref *sig-gpr* (+ (* i 16) r))
            (aref (isa.x86:x86-xmm c) r) (aref *sig-xmm* (+ (* i 16) r))
            (aref (isa.x86:x86-ymmh c) r) (aref *sig-ymmh* (+ (* i 16) r))))
    (setf (isa.x86:x86-rip c) (aref *sig-rip* i) (isa.x86:x86-rflags c) (aref *sig-rflags* i)
          (isa.x86:x86-mxcsr c) (wrap 32 (aref *sig-mxcsr* i)) (aref *thr-phase* i) (aref *sig-phase* i)
          (aref *thr-sig-active* i) 0)
    (setq *cpu-rip-set* 1)
    0))

(defhle "libkernel" "sceKernelInstallExceptionHandler" (sig handler)
  (if (or (= sig 0) (>= sig 128)) #x80020016 (progn (setf (aref *exc-handler* sig) handler) 0)))
(defhle "libkernel" "sceKernelRemoveExceptionHandler" (sig)
  (if (or (= sig 0) (>= sig 128)) #x80020016 (progn (setf (aref *exc-handler* sig) 0) 0)))
(defhle "libkernel" "sceKernelRaiseException" (h sig)
  (let ((t1 (thread-of-handle h)))
    (cond ((/= sig +sigusr1+) #x80020016)
          ((or (>= t1 *thr-count*) (= (aref *thr-state* t1) +thr-exited+)) #x80020003)
          (t (setf (aref *thr-sig-pending* t1) sig)
             (when (= (aref *thr-state* t1) +thr-blocked+)
               (setf (aref *thr-state* t1) +thr-run+ (aref *thr-wake-at* t1) 0 (aref *thr-timed-out* t1) 0))
             0))))

(defun thread-switch ()
  "run the next runnable thread in place of the current one (saved); with none, stop: a deadlock"
  (let ((n (thread-next)))
    (if (= n +max-threads+)
        (progn
          (say 0 "kernel: every thread waits: a deadlock")
          (dotimes (i *thr-count*)
            (when (= (aref *thr-state* i) +thr-blocked+)
              (say 0 "kernel: thread " (udec i) " waits (" (udec (aref *thr-wait-kind* i)) " "
                   (hex (aref *thr-wait-obj* i) 8) ") at " (hex (aref *thr-rip* i) 8))))
          (setq *cpu-stopped* 1 *exit-code* 1))
        (unless (= n *cur-thread*)
          (thread-save *cur-thread*)
          (setq *cur-thread* n)
          (thread-load n)
          (when (and (/= (aref *thr-sig-pending* n) 0) (= (aref *thr-sig-active* n) 0)) (signal-deliver n))))
    (setq *slice-end* (wrap 64 (+ *cpu-insns* +slice+)))
    nil))

(defun hle-tick ()
  "the end of a time slice: the next runnable thread, if another is"
  (when (and (= *cpu-nested* 0) (= *cpu-stopped* 0) (>= *cpu-insns* *slice-end*))
    (thread-wake-sleepers)
    (let ((other 0))
      (dotimes (i *thr-count*)
        (when (and (/= i *cur-thread*) (= (aref *thr-state* i) +thr-run+)) (setq other 1)))
      (if (= other 1) (thread-switch) (setq *slice-end* (wrap 64 (+ *cpu-insns* +slice+))))))
  nil)

(declaim (notinline thread-block thread-switch thread-next))
(defun thread-block (kind obj usec)
  "block the current thread on (KIND OBJ), for at most USEC microseconds (0: no limit), and run
   another: the caller returns at once, and its call is made again when the thread is woken -> 1;
   0 when it can't block (in a guest-call), and the caller goes on"
  (declare (type u64 kind obj usec))
  (if (/= *cpu-nested* 0)
      0
      (let ((i *cur-thread*))
        (setq *wait-seq* (wrap 64 (+ *wait-seq* 1)))
        (setf (aref *thr-state* i) +thr-blocked+ (aref *thr-wait-kind* i) kind (aref *thr-wait-obj* i) obj
              (aref *thr-timed-out* i) 0 (aref *thr-seq* i) *wait-seq*
              (aref *thr-wake-at* i) (if (= usec 0) 0 (+ *cpu-insns* (max 1 (* usec 1600)))))
        (setq *cpu-rip-set* 1)            ; RIP stays at the thunk: the call is made again
        (thread-switch)
        1)))

(defun thread-wait-seq () "the count of blocking waits begun so far" *wait-seq*)
(defun thread-call-done (seq th)
  "after an HLE call by thread TH, begun when THREAD-WAIT-SEQ was SEQ: a timed-out flag is for the
   one call made again after the time ran out; unless the call blocked once more, it is spent (a
   wait that timed out and then found its object free must not leave it for the thread's next wait)"
  (declare (type u64 seq) (type u32 th))
  (when (and (= seq *wait-seq*) (< th +max-threads+)) (setf (aref *thr-timed-out* th) 0))
  nil)

(defun thread-wake (kind obj)
  "wake every thread blocked on (KIND OBJ) -> how many"
  (declare (type u64 kind obj))
  (let ((n 0))
    (declare (type u32 n))
    (dotimes (i *thr-count*)
      (when (and (= (aref *thr-state* i) +thr-blocked+) (= (aref *thr-wait-kind* i) kind)
                 (= (aref *thr-wait-obj* i) obj))
        (setf (aref *thr-state* i) +thr-run+ (aref *thr-wake-at* i) 0)
        (setq n (+ n 1))))
    n))

(defun thread-wake-one (kind obj)
  "wake the thread blocked longest on (KIND OBJ) -> 1, or 0 when none is"
  (declare (type u64 kind obj))
  (let ((best +max-threads+))
    (declare (type u32 best))
    (dotimes (i *thr-count*)
      (when (and (= (aref *thr-state* i) +thr-blocked+) (= (aref *thr-wait-kind* i) kind)
                 (= (aref *thr-wait-obj* i) obj)
                 (or (= best +max-threads+) (< (aref *thr-seq* i) (aref *thr-seq* best))))
        (setq best i)))
    (if (= best +max-threads+)
        0
        (progn (setf (aref *thr-state* best) +thr-run+ (aref *thr-wake-at* best) 0) 1))))

(defun thread-yield (result)
  "return RESULT from the current call, then let the next runnable thread run (none in a guest-call)"
  (declare (type u64 result))
  (when (= *cpu-nested* 0)
    (setf (gpr 0) result)
    (setf (isa.x86:x86-rip *cpu*) (cpu-pop))
    (setq *cpu-rip-set* 1)
    (thread-switch))
  result)

;;; ---- the threads' calls ---------------------------------------------------------------------------

(defun thread-stack-top (i) (declare (type u64 i)) (+ +thr-stack-first+ (* (- i 1) +thr-stack-slot+) +thr-stack-slot+))
(defun thread-tcb (i) (declare (type u64 i)) (+ +tcb-base+ (* i +tcb-slot+) (page-up (+ *tls-static-size* 64) #x1000)))

(defun thread-exit-thunk () (+ +thunk-base+ (* 16 (hle-resolve 0 (orbis-nid "_kit_thread_exit")))))

;; attributes: a block of 64 bytes: stacksize 0, stackaddr 8, detachstate 16, policy 20, priority 24,
;; inheritsched 28, affinity 32, guardsize 40
(defun attr-new ()
  (let ((p (heap-alloc 64 16)))
    (guest-zero (wrap 32 p) 64)
    (mem-write 64 p #x10000 :le)
    (mem-write 32 (+ p 24) 700 :le)
    (mem-write 64 (+ p 32) #x7F :le)
    p))
(defun attr-obj (a) (declare (type u64 a)) (if (= a 0) 0 (mem-read 64 a :le)))

(defun thread-create (out attr entry arg name)
  "a new runnable thread running ENTRY (ARG) -> 0 or an errno; *OUT its handle"
  (declare (type u64 out attr entry arg name) (ignorable name))
  (let ((i *thr-count*))
    (declare (type u32 i))
    (dotimes (k *thr-count*) (when (and (= i *thr-count*) (> k 0) (= (aref *thr-state* k) +thr-free+)) (setq i k)))
    (if (>= i +max-threads+)
        35                                                    ; EAGAIN
        (let* ((ao (attr-obj attr))
               (size (min +thr-stack-slot+ (max #x40000 (if (= ao 0) 0 (mem-read 64 ao :le)))))
               (top (thread-stack-top i)) (tcb (thread-tcb i)) (sp (- top 64)))
          (when (= i *thr-count*) (setq *thr-count* (wrap 32 (+ i 1))))
          (dotimes (r 16) (setf (aref *thr-gpr* (+ (* i 16) r)) 0 (aref *thr-xmm* (+ (* i 16) r)) 0
                                (aref *thr-ymmh* (+ (* i 16) r)) 0))
          (dotimes (k 256) (setf (aref *thr-tsd* (+ (* i 256) k)) 0))
          (guest-zero (wrap 32 (thread-handle i)) 256)
          (tls-setup tcb)
          ;; the entry is called: its return address the exit thunk, RSP + 8 a multiple of 16
          (setq sp (- (logand sp (lognot 15)) 8))
          (mem-write 64 sp (thread-exit-thunk) :le)
          (setf (aref *thr-gpr* (+ (* i 16) 4)) sp (aref *thr-gpr* (+ (* i 16) 7)) arg
                (aref *thr-rip* i) entry (aref *thr-rflags* i) 2 (aref *thr-mxcsr* i) #x1F80
                (aref *thr-x87* i) #xFFFF0000037F   ; FNINIT's words: fcw 37F, fsw 0, ftw FFFF
                (aref *thr-fs* i) tcb (aref *thr-gs* i) 0
                (aref *thr-state* i) +thr-run+ (aref *thr-phase* i) 0 (aref *thr-timed-out* i) 0
                (aref *thr-entry* i) entry (aref *thr-arg* i) arg (aref *thr-ret* i) 0
                (aref *thr-stack* i) (- top size) (aref *thr-stacksize* i) size
                (aref *thr-detached* i) (if (= ao 0) 0 (mem-read 32 (+ ao 16) :le)) (aref *thr-prio* i) 700)
          (say 1 "kernel: thread " (udec i) " created at " (hex entry 8) " ("
               (text (wrap 32 name) (if (= name 0) 0 (cstr-len (wrap 32 name) 32))) ")")
          (mem-write 64 out (thread-handle i) :le)
          0))))

(defun thread-exit (v)
  (declare (type u64 v))
  (let ((i *cur-thread*))
    (say 2 "kernel: thread " (udec i) " exits (" (hex v 8) ")")
    (setf (aref *thr-ret* i) v (aref *thr-state* i) (if (= (aref *thr-detached* i) 1) +thr-free+ +thr-exited+))
    (thread-wake +wait-join+ (thread-handle i))
    (if (= i 0)
        (setq *cpu-stopped* 1 *exit-code* v)
        (progn (setq *cpu-rip-set* 1) (thread-switch)))
    0))

(defhle "kit" "_kit_thread_exit" () (thread-exit (gpr 0)))

(defmacro defpthread ((sce posix) params &body body)
  "the sce call (errors 0x80020000 + errno) and the POSIX one (the errno) of BODY's errno"
  `(progn
     ,@(when sce `((defhle "libkernel" ,sce ,params (let ((e (progn ,@body))) (if (= e 0) 0 (+ #x80020000 e))))))
     ,@(when posix `((defhle "libkernel" ,posix ,params (progn ,@body))))))

(defmacro defpthread-ok (&rest names)
  `(progn ,@(mapcar (lambda (n) `(defhle "libkernel" ,n () 0)) names)))

(defpthread ("scePthreadCreate" "pthread_create_name_np") (out attr entry arg name) (thread-create out attr entry arg name))
(defhle "libkernel" "pthread_create" (out attr entry arg) (thread-create out attr entry arg 0))
(defhle "libkernel" "scePthreadExit" (v) (thread-exit v))
(defhle "libkernel" "pthread_exit" (v) (thread-exit v))
;; libc's start hands the kernel its thread-exit hooks (the TLS destructors' runner, the atexit
;; count and report functions; the names [KYTYPS5]'s libkernel lists): a thread's end runs no
;; hooks here, as the program's atexit handlers never run (libc.lisp)
(defhle "libkernel" "_sceKernelSetThreadDtors" (fn) 0)
(defhle "libkernel" "_sceKernelSetThreadAtexitCount" (fn) 0)
(defhle "libkernel" "_sceKernelSetThreadAtexitReport" (fn) 0)
(defhle "libkernel" "scePthreadSelf" () (thread-handle *cur-thread*))
(defhle "libkernel" "pthread_self" () (thread-handle *cur-thread*))
(defhle "libkernel" "scePthreadGetthreadid" () (+ *cur-thread* 1))
(defhle "libkernel" "pthread_getthreadid_np" () (+ *cur-thread* 1))
(defhle "libkernel" "scePthreadEqual" (a b) (b2i (= a b)))
(defhle "libkernel" "pthread_equal" (a b) (b2i (= a b)))

(defun thread-join (h out)
  (declare (type u64 h out))
  (let ((t1 (thread-of-handle h)))
    (cond ((or (>= t1 *thr-count*) (= (aref *thr-state* t1) +thr-free+)) 3)       ; ESRCH
          ((= t1 *cur-thread*) 11)                                                 ; EDEADLK
          ((= (aref *thr-state* t1) +thr-exited+)
           (unless (= out 0) (mem-write 64 out (aref *thr-ret* t1) :le))
           (setf (aref *thr-state* t1) +thr-free+)
           0)
          ((= (thread-block +wait-join+ h 0) 1) 0)
          (t 0))))
(defpthread ("scePthreadJoin" "pthread_join") (h out) (thread-join h out))
(defpthread ("scePthreadDetach" "pthread_detach") (h)
  (let ((t1 (thread-of-handle h)))
    (when (< t1 *thr-count*) (setf (aref *thr-detached* t1) 1))
    0))
(defhle "libkernel" "scePthreadYield" () (thread-yield 0))
(defhle "libkernel" "pthread_yield" () (thread-yield 0))
(defhle "libkernel" "sched_yield" () (thread-yield 0))

;; sleeps: the first call blocks until the time, the second (woken by it) returns
(defun thread-sleep (usec)
  (declare (type u64 usec))
  (cond ((= (thread-phase) 1) (set-thread-phase 0) 0)
        ((= usec 0) (thread-yield 0))
        (t (set-thread-phase 1)
           (when (= (thread-block +wait-sleep+ 0 usec) 0)
             (set-thread-phase 0)
             (setq *cpu-insns* (wrap 64 (+ *cpu-insns* (* usec 1600)))))
           0)))
(defhle "libkernel" "sceKernelUsleep" (usec) (thread-sleep usec))

;; the PS5's waits on an address (a futex): (addr expected *timeout-usec): when the value there is
;; still EXPECTED, block until a wake on the address or the timeout (ETIMEDOUT); else return at once.
;; A wake (addr count) wakes them all, the count not kept to (a woken thread finds the value changed
;; or waits again: the guest loops). Arguments as [KYTYPS5] src/libs/libKernel.cpp has them.
(defun sync-wait (addr same timeout)
  (declare (type u64 addr timeout) (type boolean same))
  (cond ((= (thread-phase) 1)
         (set-thread-phase 0)
         (if (= (thread-timed-out-p) 1)
             (progn (setf (aref *thr-timed-out* *cur-thread*) 0) #x8002003C)
             0))
        ((not same) 0)
        (t (set-thread-phase 1)
           (when (= (thread-block +wait-addr+ addr (if (= timeout 0) 0 (max 1 (mem-read 32 timeout :le)))) 0)
             (set-thread-phase 0))
           0)))
(defhle "libkernel" "sceKernelSyncOnAddressWait" (addr expected timeout)
  (sync-wait addr (= (mem-read 32 addr :le) (wrap 32 expected)) timeout))
(defhle "libkernel" "sceKernelSyncOnAddressWait32" (addr expected timeout)
  (sync-wait addr (= (mem-read 32 addr :le) (wrap 32 expected)) timeout))
(defhle "libkernel" "sceKernelSyncOnAddressWait64" (addr expected timeout)
  (sync-wait addr (= (mem-read 64 addr :le) expected) timeout))
(defhle "libkernel" "sceKernelSyncOnAddressWake" (addr count)
  (thread-wake +wait-addr+ addr)
  0)
(defhle "libkernel" "usleep" (usec) (thread-sleep usec))
(defun timespec-usec (ts) (declare (type u64 ts)) (+ (* 1000000 (mem-read 64 ts :le)) (floor (mem-read 64 (+ ts 8) :le) 1000)))
(defhle "libkernel" "nanosleep" (req rem) (thread-sleep (timespec-usec req)))
(defhle "libkernel" "_nanosleep" (req rem) (thread-sleep (timespec-usec req)))
(defhle "libkernel" "sceKernelNanosleep" (req rem) (thread-sleep (timespec-usec req)))
(defhle "libkernel" "sceKernelSleep" (sec) (thread-sleep (* sec 1000000)))

;; priorities, affinity, names: kept or ignored
(defpthread ("scePthreadGetprio" "pthread_getprio") (h out) (mem-write 32 out 700 :le) 0)
(defpthread-ok "scePthreadSetprio" "pthread_setprio" "scePthreadRename" "pthread_rename_np" "pthread_set_name_np"
  "scePthreadSetaffinity" "pthread_setaffinity_np" "scePthreadSetschedparam" "pthread_setschedparam"
  "pthread_setcancelstate" "pthread_setcanceltype" "pthread_testcancel" "pthread_sigmask"
  "scePthreadSetDefaultstacksize")
(defpthread ("scePthreadGetaffinity" "pthread_getaffinity_np") (h out) (mem-write 64 out #x7F :le) 0)
(defpthread ("scePthreadGetschedparam" "pthread_getschedparam") (h policy param)
  (mem-write 32 policy 1 :le) (mem-write 32 param 700 :le) 0)
(defhle "libkernel" "sched_get_priority_max" (policy) 256)
(defhle "libkernel" "sched_get_priority_min" (policy) 767)

;; attributes
(defpthread ("scePthreadAttrInit" "pthread_attr_init") (a) (mem-write 64 a (attr-new) :le) 0)
(defpthread ("scePthreadAttrDestroy" "pthread_attr_destroy") (a) 0)
(defmacro defattr-set (sce posix off size)
  `(defpthread (,sce ,posix) (a v) (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write ,size (+ o ,off) v :le) 0)))))
(defmacro defattr-get (sce posix off size)
  `(defpthread (,sce ,posix) (a out) (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write ,size out (mem-read ,size (+ o ,off) :le) :le) 0)))))
(defattr-set "scePthreadAttrSetstacksize" "pthread_attr_setstacksize" 0 64)
(defattr-get "scePthreadAttrGetstacksize" "pthread_attr_getstacksize" 0 64)
(defattr-set "scePthreadAttrSetstackaddr" "pthread_attr_setstackaddr" 8 64)
(defattr-get "scePthreadAttrGetstackaddr" "pthread_attr_getstackaddr" 8 64)
(defattr-set "scePthreadAttrSetdetachstate" "pthread_attr_setdetachstate" 16 32)
(defattr-get "scePthreadAttrGetdetachstate" "pthread_attr_getdetachstate" 16 32)
(defattr-set "scePthreadAttrSetschedpolicy" "pthread_attr_setschedpolicy" 20 32)
(defattr-get "scePthreadAttrGetschedpolicy" "pthread_attr_getschedpolicy" 20 32)
(defattr-set "scePthreadAttrSetinheritsched" "pthread_attr_setinheritsched" 28 32)
(defattr-get "scePthreadAttrGetinheritsched" "pthread_attr_getinheritsched" 28 32)
(defattr-set "scePthreadAttrSetaffinity" "pthread_attr_setaffinity_np" 32 64)
(defattr-get "scePthreadAttrGetaffinity" "pthread_attr_getaffinity_np" 32 64)
(defattr-set "scePthreadAttrSetguardsize" "pthread_attr_setguardsize" 40 64)
(defattr-get "scePthreadAttrGetguardsize" "pthread_attr_getguardsize" 40 64)
;; (attr *param): struct sched_param {int priority}
(defpthread ("scePthreadAttrSetschedparam" "pthread_attr_setschedparam") (a p)
  (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write 32 (+ o 24) (mem-read 32 p :le) :le) 0))))
(defpthread ("scePthreadAttrGetschedparam" "pthread_attr_getschedparam") (a p)
  (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write 32 p (mem-read 32 (+ o 24) :le) :le) 0))))
;; (attr *addr *size)
(defpthread ("scePthreadAttrGetstack" "pthread_attr_getstack") (a addr size)
  (let ((o (attr-obj a)))
    (if (= o 0) 22 (progn (mem-write 64 addr (mem-read 64 (+ o 8) :le) :le) (mem-write 64 size (mem-read 64 o :le) :le) 0))))
(defpthread ("scePthreadAttrSetstack" "pthread_attr_setstack") (a addr size)
  (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write 64 (+ o 8) addr :le) (mem-write 64 o size :le) 0))))
;; (thread *attr): the thread's attributes into an initialised attribute object
(defun thread-attr-get (h a)
  (declare (type u64 h a))
  (let ((t1 (thread-of-handle h)) (o (attr-obj a)))
    (cond ((>= t1 *thr-count*) 3)
          ((= o 0) 22)
          (t (if (= t1 0)
                 (progn (mem-write 64 o +main-stack-size+ :le) (mem-write 64 (+ o 8) +stack-base+ :le))
                 (progn (mem-write 64 o (aref *thr-stacksize* t1) :le) (mem-write 64 (+ o 8) (aref *thr-stack* t1) :le)))
             (mem-write 32 (+ o 16) (aref *thr-detached* t1) :le)
             0))))
(defpthread ("scePthreadAttrGet" "pthread_attr_get_np") (h a) (thread-attr-get h a))

;; thread-specific data: keys 1..255, a value per thread
(declaim (type u32 *tsd-keys*))
(defparameter *tsd-keys* 1)
(defpthread ("scePthreadKeyCreate" "pthread_key_create") (key dtor)
  (if (>= *tsd-keys* 256)
      11
      (progn (mem-write 32 key *tsd-keys* :le) (setq *tsd-keys* (wrap 32 (+ *tsd-keys* 1))) 0)))
(defpthread ("scePthreadKeyDelete" "pthread_key_delete") (key) 0)
(defhle "libkernel" "scePthreadGetspecific" (key) (aref *thr-tsd* (+ (* *cur-thread* 256) (logand key 255))))
(defhle "libkernel" "pthread_getspecific" (key) (aref *thr-tsd* (+ (* *cur-thread* 256) (logand key 255))))
(defpthread ("scePthreadSetspecific" "pthread_setspecific") (key v)
  (setf (aref *thr-tsd* (+ (* *cur-thread* 256) (logand key 255))) v)
  0)

;; (once *fn): pthread_once_t {int state, pthread_mutex_t mutex}: 0 needs the call, 2 done. The call
;; is made as guest code returning to the caller of pthread_once (whose result is then fn's).
(defun thread-once (o fn)
  (declare (type u64 o fn))
  (if (/= (mem-read 32 o :le) 0)
      0
      (progn (mem-write 32 o 2 :le)
             (setf (isa.x86:x86-rip *cpu*) fn)
             (setq *cpu-rip-set* 1)
             0)))
(defpthread ("scePthreadOnce" "pthread_once") (o fn) (thread-once o fn))

;;; ---- mutexes ------------------------------------------------------------------------------------
;;; A mutex: owner (thread + 1, 0 when free) at 0, count at 4, type at 8 (1 errorcheck, 2 recursive,
;;; 3 normal, 4 adaptive: SCE_PTHREAD_MUTEX_*). An attribute: type at 0, protocol at 4.

(defun mutex-new (type)
  (declare (type u64 type))
  (let ((p (heap-alloc 32 16))) (guest-zero (wrap 32 p) 32) (mem-write 32 (+ p 8) type :le) p))

(defun mutex-obj (m)
  "the mutex block of the mutex at M (made on first use: FreeBSD's static initialisers are 0..3)"
  (declare (type u64 m))
  (let ((o (mem-read 64 m :le)))
    (if (< o 4)
        (let ((p (mutex-new 1))) (mem-write 64 m p :le) p)
        o)))

(defun mutex-init (m attr)
  (declare (type u64 m attr))
  (let ((ao (attr-obj attr)))
    (mem-write 64 m (mutex-new (if (= ao 0) 1 (max 1 (mem-read 32 ao :le)))) :le)
    0))

(defun mutex-lock (m try)
  "lock the mutex at M -> 0 or an errno; blocks (unless TRY) when another thread has it"
  (declare (type u64 m try))
  (let* ((o (mutex-obj m)) (owner (mem-read 32 o :le)) (me (+ *cur-thread* 1)))
    (cond ((= owner 0) (mem-write 32 o me :le) (mem-write 32 (+ o 4) 1 :le) 0)
          ((= owner me)
           (if (= (mem-read 32 (+ o 8) :le) 2)
               (progn (mem-write 32 (+ o 4) (+ 1 (mem-read 32 (+ o 4) :le)) :le) 0)
               (if (= try 1) 16 11)))                                   ; EBUSY, EDEADLK
          ((= try 1) 16)
          ((= (thread-block +wait-mutex+ o 0) 1) 0)
          (t (mem-write 32 o me :le) (mem-write 32 (+ o 4) 1 :le) 0))))

(defun mutex-unlock (m)
  (declare (type u64 m))
  (let* ((o (mutex-obj m)) (me (+ *cur-thread* 1)))
    (if (/= (mem-read 32 o :le) me)
        1                                                               ; EPERM
        (let ((n (- (mem-read 32 (+ o 4) :le) 1)))
          (mem-write 32 (+ o 4) (max 0 n) :le)
          (when (<= n 0)
            (mem-write 32 o 0 :le)
            (thread-wake +wait-mutex+ o))
          0))))

(defpthread ("scePthreadMutexInit" "pthread_mutex_init") (m attr) (mutex-init m attr))
(defpthread ("scePthreadMutexDestroy" "pthread_mutex_destroy") (m) 0)
(defpthread ("scePthreadMutexLock" "pthread_mutex_lock") (m) (mutex-lock m 0))
(defpthread ("scePthreadMutexTrylock" "pthread_mutex_trylock") (m) (mutex-lock m 1))
(defpthread ("scePthreadMutexTimedlock" "pthread_mutex_timedlock") (m t1) (mutex-lock m 0))
(defpthread ("scePthreadMutexUnlock" "pthread_mutex_unlock") (m) (mutex-unlock m))
(defhle "libkernel" "pthread_mutex_isowned_np" (m)
  (let ((o (mem-read 64 m :le))) (if (< o 4) 0 (b2i (= (mem-read 32 o :le) (+ *cur-thread* 1))))))
(defpthread ("scePthreadMutexattrInit" "pthread_mutexattr_init") (a)
  (let ((p (heap-alloc 16 16))) (guest-zero (wrap 32 p) 16) (mem-write 32 p 1 :le) (mem-write 64 a p :le) 0))
(defpthread ("scePthreadMutexattrDestroy" "pthread_mutexattr_destroy") (a) 0)
(defpthread ("scePthreadMutexattrSettype" "pthread_mutexattr_settype") (a type)
  (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write 32 o type :le) 0))))
(defpthread ("scePthreadMutexattrGettype" "pthread_mutexattr_gettype") (a out)
  (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write 32 out (mem-read 32 o :le) :le) 0))))
(defpthread ("scePthreadMutexattrSetprotocol" "pthread_mutexattr_setprotocol") (a p)
  (let ((o (attr-obj a))) (if (= o 0) 22 (progn (mem-write 32 (+ o 4) p :le) 0))))
(defpthread-ok "scePthreadMutexattrSetpshared" "pthread_mutexattr_setpshared" "scePthreadMutexattrSetprioceiling"
  "pthread_mutexattr_setkind_np" "pthread_mutex_setname_np")

;;; ---- condition variables ----------------------------------------------------------------------
;;; A condition variable is a block of 16 bytes (nothing in it: waiters are blocked threads). A wait
;;; gives up the mutex (keeping its count in the thread), blocks (phase 1); woken, it takes the mutex
;;; again (blocking on it, still phase 1, while another thread has it).

(defun cond-obj (c)
  (declare (type u64 c))
  (let ((o (mem-read 64 c :le)))
    (if (< o 4) (let ((p (heap-alloc 16 16))) (guest-zero (wrap 32 p) 16) (mem-write 64 c p :le) p) o)))

(defun cond-reacquire (mo)
  "a woken wait takes the mutex block MO again (or blocks on it) -> 0, or ETIMEDOUT"
  (declare (type u64 mo))
  (let ((owner (mem-read 32 mo :le)) (me (+ *cur-thread* 1)))
    (when (= (thread-timed-out-p) 1) (set-thread-phase 2))
    (if (or (= owner 0) (= owner me) (/= *cpu-nested* 0))
        (let ((timed (thread-phase)))
          (mem-write 32 mo me :le)
          (mem-write 32 (+ mo 4) (max 1 (aref *thr-saved* *cur-thread*)) :le)
          (set-thread-phase 0)
          (if (= timed 2) 60 0))                                         ; ETIMEDOUT
        (progn (thread-block +wait-mutex+ mo 0) 0))))

(defun cond-wait (c m usec)
  "wait on the condition variable at C with the mutex at M (held), at most USEC microseconds (0: no
   limit) -> 0, or an errno"
  (declare (type u64 c m usec))
  (let* ((co (cond-obj c)) (mo (mutex-obj m)) (me (+ *cur-thread* 1)))
    (cond ((/= (thread-phase) 0) (cond-reacquire mo))
          ((/= (mem-read 32 mo :le) me) 1)                               ; EPERM
          (t
           ;; give the mutex up, keeping its count; blocked, the call is made again in phase 1
           (setf (aref *thr-saved* *cur-thread*) (mem-read 32 (+ mo 4) :le))
           (mem-write 32 mo 0 :le)
           (mem-write 32 (+ mo 4) 0 :le)
           (thread-wake +wait-mutex+ mo)
           (set-thread-phase 1)
           (if (= (thread-block +wait-cond+ co usec) 1) 0 (cond-reacquire mo))))))

(defpthread ("scePthreadCondInit" "pthread_cond_init") (c attr)
  (let ((p (heap-alloc 16 16))) (guest-zero (wrap 32 p) 16) (mem-write 64 c p :le) 0))
(defpthread ("scePthreadCondDestroy" "pthread_cond_destroy") (c) 0)
(defpthread ("scePthreadCondWait" "pthread_cond_wait") (c m) (cond-wait c m 0))
;; the sce call's time is relative, in microseconds; POSIX's an absolute struct timespec
(defhle "libkernel" "scePthreadCondTimedwait" (c m usec)
  (let ((e (cond-wait c m (max 1 usec)))) (if (= e 0) 0 (+ #x80020000 e))))
(defhle "libkernel" "pthread_cond_timedwait" (c m ts)
  (let ((now (guest-usec)) (at (timespec-usec ts)))
    (cond-wait c m (if (> at now) (- at now) 1))))
(defhle "libkernel" "pthread_cond_reltimedwait_np" (c m usec) (cond-wait c m (max 1 usec)))
(defpthread ("scePthreadCondSignal" "pthread_cond_signal") (c) (thread-wake-one +wait-cond+ (cond-obj c)) 0)
(defpthread ("scePthreadCondBroadcast" "pthread_cond_broadcast") (c) (thread-wake +wait-cond+ (cond-obj c)) 0)
(defpthread ("scePthreadCondattrInit" "pthread_condattr_init") (a) 0)
(defpthread ("scePthreadCondattrDestroy" "pthread_condattr_destroy") (a) 0)
(defpthread-ok "pthread_condattr_setclock" "pthread_condattr_setpshared" "pthread_cond_setname_np")

;;; ---- read-write locks ---------------------------------------------------------------------------
;;; A block: the writer (thread + 1) at 0, the readers' count at 4.

(defun rwlock-obj (l) (declare (type u64 l)) (cond-obj l))

(defun rwlock-lock (l wr try)
  (declare (type u64 l wr try))
  (let* ((o (rwlock-obj l)) (w (mem-read 32 o :le)) (r (mem-read 32 (+ o 4) :le)) (me (+ *cur-thread* 1)))
    (cond ((and (= wr 0) (or (= w 0) (= w me))) (mem-write 32 (+ o 4) (+ r 1) :le) 0)
          ((and (= wr 1) (= w 0) (= r 0)) (mem-write 32 o me :le) 0)
          ((and (= wr 1) (= w me)) 11)                                ; EDEADLK
          ((= try 1) 16)                                                 ; EBUSY
          ((= (thread-block +wait-rwlock+ o 0) 1) 0)
          ((= wr 1) (mem-write 32 o me :le) 0)
          (t (mem-write 32 (+ o 4) (+ r 1) :le) 0))))

(defun rwlock-unlock (l)
  (declare (type u64 l))
  (let* ((o (rwlock-obj l)) (me (+ *cur-thread* 1)))
    (cond ((= (mem-read 32 o :le) me) (mem-write 32 o 0 :le))
          ((> (mem-read 32 (+ o 4) :le) 0) (mem-write 32 (+ o 4) (- (mem-read 32 (+ o 4) :le) 1) :le)))
    (thread-wake +wait-rwlock+ o)
    0))

(defpthread ("scePthreadRwlockInit" "pthread_rwlock_init") (l attr)
  (let ((p (heap-alloc 16 16))) (guest-zero (wrap 32 p) 16) (mem-write 64 l p :le) 0))
(defpthread ("scePthreadRwlockDestroy" "pthread_rwlock_destroy") (l) 0)
(defpthread ("scePthreadRwlockRdlock" "pthread_rwlock_rdlock") (l) (rwlock-lock l 0 0))
(defpthread ("scePthreadRwlockWrlock" "pthread_rwlock_wrlock") (l) (rwlock-lock l 1 0))
(defpthread ("scePthreadRwlockTryrdlock" "pthread_rwlock_tryrdlock") (l) (rwlock-lock l 0 1))
(defpthread ("scePthreadRwlockTrywrlock" "pthread_rwlock_trywrlock") (l) (rwlock-lock l 1 1))
(defpthread ("scePthreadRwlockTimedrdlock" "pthread_rwlock_timedrdlock") (l ts) (rwlock-lock l 0 0))
(defpthread ("scePthreadRwlockTimedwrlock" "pthread_rwlock_timedwrlock") (l ts) (rwlock-lock l 1 0))
(defpthread ("scePthreadRwlockUnlock" "pthread_rwlock_unlock") (l) (rwlock-unlock l))
(defpthread ("scePthreadRwlockattrInit" "pthread_rwlockattr_init") (a) 0)
(defpthread ("scePthreadRwlockattrDestroy" "pthread_rwlockattr_destroy") (a) 0)

;;; ---- semaphores ---------------------------------------------------------------------------------
;;; The kernel's (SceKernelSema: an id) and POSIX's (sem_t: a pointer to a block): the count at 0,
;;; its maximum at 4. A wait takes NEED when there are, or blocks; a signal wakes every waiter.

(defun sema-new (init max)
  (declare (type u64 init max))
  (let ((p (heap-alloc 16 16))) (guest-zero (wrap 32 p) 16) (mem-write 32 p init :le) (mem-write 32 (+ p 4) max :le) p))

(defun sema-wait (o need usec try)
  "take NEED from the semaphore block O -> 0, EBUSY (TRY), ETIMEDOUT"
  (declare (type u64 o need usec try))
  (let ((n (mem-read 32 o :le)))
    (cond ((>= n need) (mem-write 32 o (- n need) :le) 0)
          ((= try 1) 16)
          ((= (thread-timed-out-p) 1) (setf (aref *thr-timed-out* *cur-thread*) 0) 60)
          ((= (thread-block +wait-sema+ o usec) 1) 0)
          (t 16))))

(defun sema-signal (o n)
  (declare (type u64 o n))
  (mem-write 32 o (+ n (mem-read 32 o :le)) :le)
  (thread-wake +wait-sema+ o)
  0)

;; (*sema name attr init max opt)
(defhle "libkernel" "sceKernelCreateSema" (out name attr init max opt)
  (mem-write 64 out (sema-new init max) :le)
  0)
(defhle "libkernel" "sceKernelDeleteSema" (s) 0)
;; (sema need *timeout): the timeout's microseconds, 0 no limit
(defhle "libkernel" "sceKernelWaitSema" (s need tp)
  (let ((e (sema-wait s need (if (= tp 0) 0 (max 1 (mem-read 32 tp :le))) 0))) (if (= e 0) 0 (+ #x80020000 e))))
(defhle "libkernel" "sceKernelPollSema" (s need)
  (let ((e (sema-wait s need 0 1))) (if (= e 0) 0 (+ #x80020000 e))))
(defhle "libkernel" "sceKernelSignalSema" (s n) (sema-signal s n))
(defhle "libkernel" "sceKernelCancelSema" (s n out)
  (unless (= out 0) (mem-write 32 out 0 :le))
  (mem-write 32 s n :le)
  0)

;; POSIX: -1 and errno on an error
(defun sem-ret (e) (declare (type u64 e)) (if (= e 0) 0 (progn (set-errno e) #xFFFFFFFFFFFFFFFF)))
(defhle "libkernel" "sem_init" (s pshared v) (mem-write 64 s (sema-new v #x7FFFFFFF) :le) 0)
(defhle "libkernel" "sem_destroy" (s) 0)
(defhle "libkernel" "sem_wait" (s) (sem-ret (sema-wait (mem-read 64 s :le) 1 0 0)))
(defhle "libkernel" "sem_trywait" (s) (sem-ret (let ((e (sema-wait (mem-read 64 s :le) 1 0 1))) (if (= e 16) 35 e))))
(defhle "libkernel" "sem_timedwait" (s ts)
  (let ((now (guest-usec)) (at (timespec-usec ts)))
    (sem-ret (sema-wait (mem-read 64 s :le) 1 (if (> at now) (- at now) 1) 0))))
(defhle "libkernel" "sem_post" (s) (sema-signal (mem-read 64 s :le) 1))
(defhle "libkernel" "sem_getvalue" (s out) (mem-write 32 out (mem-read 32 (mem-read 64 s :le) :le) :le) 0)

;;; ---- event flags ----------------------------------------------------------------------------------
;;; A block: the bits at 0. A wait (bits, mode: 1 all of them, 2 any; #x10 clears all once satisfied,
;;; #x20 the bits waited for) blocks until satisfied.

(defun evf-match (o bits mode)
  (declare (type u64 o bits mode))
  (let ((v (mem-read 64 o :le)))
    (if (= (logand mode 15) 2) (/= (logand v bits) 0) (= (logand v bits) bits))))

(defun evf-wait (o bits mode out usec try)
  (declare (type u64 o bits mode out usec try))
  (cond ((evf-match o bits mode)
         (unless (= out 0) (mem-write 64 out (mem-read 64 o :le) :le))
         (cond ((= (logand mode #x10) #x10) (mem-write 64 o 0 :le))
               ((= (logand mode #x20) #x20) (mem-write 64 o (logand (mem-read 64 o :le) (lognot bits)) :le)))
         0)
        ((= try 1) #x80020010)                                           ; EBUSY
        ((= (thread-timed-out-p) 1)
         (setf (aref *thr-timed-out* *cur-thread*) 0)
         (unless (= out 0) (mem-write 64 out (mem-read 64 o :le) :le))
         #x8002003C)                                                     ; ETIMEDOUT
        ((= (thread-block +wait-evf+ o usec) 1) 0)
        (t #x80020010)))

;; (*ef name attr init opt)
(defhle "libkernel" "sceKernelCreateEventFlag" (out name attr init opt)
  (let ((p (heap-alloc 16 16))) (mem-write 64 p init :le) (mem-write 64 out p :le) 0))
(defhle "libkernel" "sceKernelDeleteEventFlag" (ef) 0)
(defhle "libkernel" "sceKernelSetEventFlag" (ef bits)
  (mem-write 64 ef (logior bits (mem-read 64 ef :le)) :le)
  (thread-wake +wait-evf+ ef)
  0)
(defhle "libkernel" "sceKernelClearEventFlag" (ef bits) (mem-write 64 ef (logand bits (mem-read 64 ef :le)) :le) 0)
;; (ef bits mode *result *timeout)
(defhle "libkernel" "sceKernelWaitEventFlag" (ef bits mode out tp)
  (evf-wait ef bits mode out (if (= tp 0) 0 (max 1 (mem-read 32 tp :le))) 0))
(defhle "libkernel" "sceKernelPollEventFlag" (ef bits mode out) (evf-wait ef bits mode out 0 1))
(defhle "libkernel" "sceKernelCancelEventFlag" (ef bits out)
  (unless (= out 0) (mem-write 32 out 0 :le))
  (mem-write 64 ef bits :le)
  0)

;; at a run's end (--log 2): each thread's state, what it waits for, its RIP
(defun thread-say-all ()
  (dotimes (i *thr-count*)
    (say 0 "kernel: thread " (udec i) " state " (udec (aref *thr-state* i)) " wait " (udec (aref *thr-wait-kind* i))
         " on " (hex (aref *thr-wait-obj* i) 1) " until " (udec (aref *thr-wake-at* i))
         " rip " (hex (if (= i *cur-thread*) (isa.x86:x86-rip *cpu*) (aref *thr-rip* i)) 8)
         " ret " (hex (mem-read 64 (if (= i *cur-thread*) (gpr 4) (aref *thr-gpr* (+ (* i 16) 4))) :le) 8))
    (let ((r (aref *thr-rip* i)))
      (when (and (/= i *cur-thread*) (>= r +thunk-base+) (< r (+ +thunk-base+ +unk-thunks+)))
        (host-write-string "  in ") (hle-name (wrap 32 (floor (- r +thunk-base+) 16))) (host-newline)))
    ;; its frame-pointer chain (return addresses, as --log 3's HLE lines: /tmp/ps4tools/il2name.sh names them)
    (let ((bp (if (= i *cur-thread*) (gpr 5) (aref *thr-gpr* (+ (* i 16) 5)))))
      (declare (type u64 bp))
      (host-write-string "  frames")
      (dotimes (k 24)
        (when (and (> bp #x1000000) (< bp #x100000000))
          (host-write-string " ") (host-write-hex (mem-read 64 (+ bp 8) :le) 1)
          (setq bp (mem-read 64 bp :le))))
      (host-newline)))
  nil)
