;;;; thread.lisp - the kernel's threads and the user memory partition, high-level.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; ThreadManForUser's threads on cpu.lisp's scheduler: a thread is created
;;;; dormant with its stack (taken from the top of the user partition), started
;;;; with its argument block copied to its stack's top (a0 its size, a1 its
;;;; address, as the console does [PPSSPP] __KernelStartThread), and ends when
;;;; it returns (ra the thread-return stub, v0 its exit status) or exits. A
;;;; thread's UID is #x100 plus its slot. SysMemUserForUser's blocks come from
;;;; the same partition, the low ones upward from the program's end, the high
;;;; ones (and stacks) downward from its top. The program's first thread runs
;;;; its entry (module_start of a PRX, _start of an ELF) at priority 32 with a
;;;; 256 KiB stack.

(in-package :sys.psp)

(defconstant +uid-base+ #x100)
(declaim (type u32 *mem-low* *mem-high*))
(defparameter *mem-low* 0)
(defparameter *mem-high* 0)

;; SIZE bytes of the user partition, from below (LOW 1) or from the top -> the address, 0 when none is left
(defun user-alloc (size low)
  (declare (type u32 size low))
  (let ((n (logand (+ size 255) #xFFFFFF00)))
    (if (> (+ *mem-low* n) *mem-high*)
        0
        (if (= low 1)
            (let ((a *mem-low*)) (setq *mem-low* (+ *mem-low* n)) a)
            (progn (setq *mem-high* (- *mem-high* n)) *mem-high*)))))

(defun th-slot (uid)
  "the slot of thread UID, or -1"
  (declare (type u32 uid))
  (let ((i (- uid +uid-base+)))
    (if (and (>= i 0) (< i +max-threads+) (/= (aref *th-state* i) +th-free+)) i -1)))

(defun th-free-slot ()
  (let ((n -1))
    (dotimes (i +max-threads+) (when (and (< n 0) (= (aref *th-state* i) +th-free+)) (setq n i)))
    n))

;; a new dormant thread: its name, entry, priority and stack -> its UID, or an error
(defun th-create (name entry prio stack-size)
  (declare (type u32 name entry prio stack-size))
  (let ((i (th-free-slot)))
    (if (< i 0)
        #x800201A4                    ; SCE_KERNEL_ERROR_NO_MEMORY
        (let* ((size (max stack-size #x200)) (base (user-alloc size 0)))
          (if (= base 0)
              #x800200D9              ; SCE_KERNEL_ERROR_NO_MEMORY (the partition)
              (progn
                (setf (aref *th-state* i) +th-dormant+ (aref *th-prio* i) prio (aref *th-entry* i) entry
                      (aref *th-stack* i) (+ base size) (aref *th-stack-size* i) size (aref *th-name* i) name
                      (aref *th-gp* i) *mod-gp* (aref *th-wake* i) 0 (aref *th-wait* i) 0 (aref *th-exit* i) 0)
                ;; the console fills a new stack with FFh [PPSSPP]
                (dotimes (k (floor size 4)) (mem-write 32 (+ base (* 4 k)) #xFFFFFFFF :le))
                (+ +uid-base+ i)))))))

;; start slot I: its argument block (LEN bytes at P) on its stack, ready; RA its return
(defun th-start (i len p ra)
  (declare (type u32 i len p ra))
  (let* ((top (aref *th-stack* i)) (n (logand (+ len 15) #xFFFFFFF0)) (args (- top n)))
    (when (and (> len 0) (/= p 0)) (guest-move args (logand p #x1FFFFFFF) len))
    (ctx-new i (aref *th-entry* i) (- args 64) (aref *th-gp* i) ra len (if (> len 0) args 0))
    (setf (aref *th-state* i) +th-ready+)
    nil))

;; the program's first thread: its entry with ARGV (the program's path, LEN bytes at PATH) as its
;; argument block, on the machine's start
(defun hle-start (path len)
  (declare (type u32 path len))
  (setq *mem-low* (logand (+ *mod-end* 255) #xFFFFFF00) *mem-high* +ram-end+)
  (let ((uid (th-create 0 *mod-entry* 32 #x40000)))
    (if (>= uid #x80000000)
        (progn (say 0 "psp: no memory for the first thread") (setq *cpu-stopped* 1))
        (let ((i (- uid +uid-base+)))
          (th-start i (+ len 1) path (+ +stub-base+ 8))
          (setq *th-cur* i)
          (ctx-load i)
          ;; a user program runs with the CPU's interrupts enabled
          (setf (mips-ic *cpu*) 1))))
  nil)

;; the current thread ends with STATUS: dormant, its waiters woken, another scheduled
(defun th-end (status)
  (declare (type u32 status))
  (let ((me *th-cur*))
    (setf (aref *th-state* me) +th-dormant+ (aref *th-exit* me) status)
    (dotimes (i +max-threads+)
      (when (and (= (aref *th-state* i) +th-waiting+) (= (aref *th-wait* i) 1) (= (aref *th-wait-id* i) (+ +uid-base+ me)))
        (setf (aref *th-state* i) +th-ready+ (aref *th-wait* i) 0 (aref *th-wake* i) 0
              (aref *ctx-gpr* (+ (* i 32) 2)) status)))
    (setq *hle-switched* 1)
    (th-schedule)
    nil))

;; the special stubs (cpu.lisp): a thread returned (v0 its status); module_start returned
(defun thread-return () (th-end (wrap 32 (aref (mips-gpr *cpu*) 2))))
(defun start-return () (th-end (wrap 32 (aref (mips-gpr *cpu*) 2))))

;;; ---- ThreadManForUser ------------------------------------------------------------------

(defphle #x446D8DE6 "sceKernelCreateThread" (name entry prio stack attr opt) (th-create name entry prio stack))
(defphle #xF475845D "sceKernelStartThread" (uid len p)
  (let ((i (th-slot uid)))
    (cond ((< i 0) #x80020198)                            ; SCE_KERNEL_ERROR_UNKNOWN_THID
          ((/= (aref *th-state* i) +th-dormant+) #x800201A2) ; SCE_KERNEL_ERROR_NOT_DORMANT
          (t (th-start i len p +stub-base+)
             ;; a thread of a higher priority runs at once
             (when (< (aref *th-prio* i) (aref *th-prio* *th-cur*))
               (setf (aref (mips-gpr *cpu*) 2) 0)
               (th-save-current)
               (setq *hle-switched* 1)
               (th-schedule))
             0))))
(defphle #xAA73C935 "sceKernelExitThread" (status) (th-end status) 0)
(defphle #x809CE29B "sceKernelExitDeleteThread" (status)
  (let ((me *th-cur*)) (th-end status) (setf (aref *th-state* me) +th-free+)) 0)
(defphle #x9FA03CD3 "sceKernelDeleteThread" (uid)
  (let ((i (th-slot uid)))
    (cond ((< i 0) #x80020198)
          ((/= (aref *th-state* i) +th-dormant+) #x800201A2)
          (t (setf (aref *th-state* i) +th-free+) 0))))
(defphle #x616403BA "sceKernelTerminateThread" (uid)
  (let ((i (th-slot uid)))
    (if (< i 0) #x80020198 (progn (setf (aref *th-state* i) +th-dormant+) 0))))
(defphle #x293B45B8 "sceKernelGetThreadId" () (+ +uid-base+ *th-cur*))
(defphle #x94AA61EE "sceKernelGetThreadCurrentPriority" () (aref *th-prio* *th-cur*))
(defphle #xCEADEB47 "sceKernelDelayThread" (usec) (hle-wait 2 0 (+ (now-usec) (max usec 1))))
(defphle #x68DA9E36 "sceKernelDelayThreadCB" (usec) (hle-wait 2 0 (+ (now-usec) (max usec 1))))
;; sleeping waits for a wakeup no thread of these programs sends: for ever
(defphle #x9ACE131E "sceKernelSleepThread" () (hle-wait 3 0 0))
(defphle #x82826F70 "sceKernelSleepThreadCB" () (hle-wait 3 0 0))
(defphle #x278C0DF5 "sceKernelWaitThreadEnd" (uid timeout)
  (let ((i (th-slot uid)))
    (cond ((< i 0) #x80020198)
          ((= (aref *th-state* i) +th-dormant+) (aref *th-exit* i))
          (t (hle-wait 1 uid 0)))))
(defphle #xE81CAF8F "sceKernelCreateCallback" (name func arg) #x200)
(defphle #x369ED59D "sceKernelGetSystemTimeLow" () (wrap 32 (now-usec)))
(defphle #x82BC5777 "sceKernelGetSystemTimeWide" () (phle-result64 (now-usec)))
(defphle #xDB738F35 "sceKernelGetSystemTime" (p)
  (let ((t0 (now-usec)) (a (logand p #x1FFFFFFF)))
    (mem-write 32 a (wrap 32 t0) :le) (mem-write 32 (+ a 4) (wrap 32 (ash t0 -32)) :le) 0))

;;; ---- the lightweight mutexes newlib's locks use: one thread at a time takes them here --------

(defphle #x19CFF145 "sceKernelCreateLwMutex" (work name attr count opt) 0)
(defphle #x60107536 "sceKernelDeleteLwMutex" (work) 0)
(defphle #xBEA46419 "sceKernelLockLwMutex" (work count timeout) 0)
(defphle #x15B6446B "sceKernelUnlockLwMutex" (work count) 0)

;;; ---- SysMemUserForUser ------------------------------------------------------------------
;;; blocks of the user partition: a block's UID is its address

(defphle #xA291F107 "sceKernelMaxFreeMemSize" () (- *mem-high* *mem-low*))
(defphle #xF919F628 "sceKernelTotalFreeMemSize" () (- *mem-high* *mem-low*))
(defphle #x237DBD4F "sceKernelAllocPartitionMemory" (part name type size addr)
  (let ((a (user-alloc size (if (= type 1) 0 1))))
    (if (= a 0) #x800200D9 a)))
(defphle #xB6D61D02 "sceKernelFreePartitionMemory" (uid) 0)
(defphle #x9D9A5BA1 "sceKernelGetBlockHeadAddr" (uid) uid)
;; the firmware version a 6.60 console answers [PPSSPP]
(defphle #x3FC9AE6A "sceKernelDevkitVersion" () #x06060010)
(defphle #xFC114573 "sceKernelGetCompiledSdkVersion" () 0)

;;; ---- semaphores ---------------------------------------------------------------------------
;;; a semaphore's UID is #x400 plus its slot; a wait takes SIGNAL from the count, or waits (wait kind 4)
;;; until a signal leaves enough, the waiters served by priority; the timeout's pointer (0: none) holds
;;; microseconds

(defconstant +sema-base+ #x400)
(def-th-array *sema-used* (unsigned-byte 8) 64)
(def-th-array *sema-count* (signed-byte 32) 64)
(def-th-array *sema-max* (signed-byte 32) 64)
(def-th-array *th-need* (signed-byte 32) 64)          ; what a thread waiting on a semaphore takes

(defun sema-slot (uid)
  (declare (type u32 uid))
  (let ((i (- uid +sema-base+)))
    (if (and (>= i 0) (< i 64) (= (aref *sema-used* i) 1)) i -1)))

;; the waiters of semaphore UID that its count now lets go, by priority
(defun sema-wake (s)
  (declare (type u32 s))
  (loop
    (let ((best -1))
      (dotimes (i +max-threads+)
        (when (and (= (aref *th-state* i) +th-waiting+) (= (aref *th-wait* i) 4)
                   (= (aref *th-wait-id* i) (+ +sema-base+ s)) (<= (aref *th-need* i) (aref *sema-count* s))
                   (or (< best 0) (< (aref *th-prio* i) (aref *th-prio* best))))
          (setq best i)))
      (when (< best 0) (return))
      (setf (aref *sema-count* s) (- (aref *sema-count* s) (aref *th-need* best))
            (aref *th-state* best) +th-ready+ (aref *th-wait* best) 0 (aref *th-wake* best) 0
            (aref *ctx-gpr* (+ (* best 32) 2)) 0)))
  nil)

(defphle #xD6DA4BA1 "sceKernelCreateSema" (name attr init max opt)
  (let ((n -1))
    (dotimes (i 64) (when (and (< n 0) (= (aref *sema-used* i) 0)) (setq n i)))
    (if (< n 0)
        #x800201A4
        (progn (setf (aref *sema-used* n) 1 (aref *sema-count* n) (sext 32 init) (aref *sema-max* n) (sext 32 max))
               (+ +sema-base+ n)))))
(defphle #x28B6489C "sceKernelDeleteSema" (uid)
  (let ((s (sema-slot uid))) (if (< s 0) #x800201A3 (progn (setf (aref *sema-used* s) 0) 0))))
(defphle #x3F53E640 "sceKernelSignalSema" (uid signal)
  (let ((s (sema-slot uid)))
    (cond ((< s 0) #x800201A3)                             ; SCE_KERNEL_ERROR_UNKNOWN_SEMID
          ((> (+ (aref *sema-count* s) (sext 32 signal)) (aref *sema-max* s)) #x800201AD) ; SEMA_OVF
          (t (setf (aref *sema-count* s) (+ (aref *sema-count* s) (sext 32 signal)))
             (sema-wake s)
             0))))
(defphle #x4E3A1105 "sceKernelWaitSema" (uid signal timeout)
  (let ((s (sema-slot uid)))
    (cond ((< s 0) #x800201A3)
          ((<= (sext 32 signal) (aref *sema-count* s))
           (setf (aref *sema-count* s) (- (aref *sema-count* s) (sext 32 signal))) 0)
          (t (setf (aref *th-need* *th-cur*) (sext 32 signal))
             (hle-wait 4 uid (if (= timeout 0) 0
                                 (+ (now-usec) (max 1 (mem-read 32 (logand timeout #x1FFFFFFF) :le)))))))))
(defphle #x58B1F937 "sceKernelPollSema" (uid signal)
  (let ((s (sema-slot uid)))
    (cond ((< s 0) #x800201A3)
          ((<= (sext 32 signal) (aref *sema-count* s))
           (setf (aref *sema-count* s) (- (aref *sema-count* s) (sext 32 signal))) 0)
          (t #x800201AC))))                                 ; SEMA_ZERO

;;; ---- a thread's status ([PSPSDK] SceKernelThreadInfo) -----------------------------------------

(defphle #x17C1684E "sceKernelReferThreadStatus" (uid info)
  (let ((i (if (= uid 0) *th-cur* (th-slot uid))) (p (logand info #x1FFFFFFF)))
    (if (< i 0)
        #x80020198
        (let ((st (case (aref *th-state* i) (1 16) (2 (if (= i *th-cur*) 1 2)) (t 4))))
          (guest-zero (+ p 4) 100)
          (mem-write 32 (+ p 40) st :le)
          (mem-write 32 (+ p 44) (aref *th-entry* i) :le)
          (mem-write 32 (+ p 48) (- (aref *th-stack* i) (aref *th-stack-size* i)) :le)
          (mem-write 32 (+ p 52) (aref *th-stack-size* i) :le)
          (mem-write 32 (+ p 56) (aref *th-gp* i) :le)
          (mem-write 32 (+ p 60) (aref *th-prio* i) :le)
          (mem-write 32 (+ p 64) (aref *th-prio* i) :le)
          (mem-write 32 (+ p 80) (aref *th-exit* i) :le)
          0))))
