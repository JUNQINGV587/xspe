;;;; kernel.lisp - libkernel's HLE: memory, time, files under /app0, the pthread calls of one thread.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What the kernel hands out lies in +kmem-base+..+kmem-end+ (params.lisp):
;;;; one bump allocator serves direct memory (an offset is its address less
;;;; +kmem-base+, so mapping it is adding it back), flexible memory and the
;;;; C library's heap (libc.lisp). Time is the guest's own: instructions run
;;;; at 1.6 GHz (the Jaguar's clock), so a run is the same each time.
;;;; Files are read-only, by the host's file interface (lib/hosts.lisp):
;;;; "/app0/..." is the game's directory. Threads: one, the main thread; a
;;;; mutex is always free, a created thread is recorded and does not run
;;;; yet (the scheduler is to come). Names and NIDs as shadPS4's
;;;; src/core/libraries/kernel declares them [SHADPS4]; the errno values are
;;;; FreeBSD's (sys/errno.h), the clocks POSIX's.

(in-package :sys.orbis)

(defconstant +hle-data+ (+ +kdata-base+ #x30000))   ; errno, then the file table
(defconstant +errno-ea+ +hle-data+)
(defconstant +max-fds+ 64)
(defconstant +fd-first+ 3)

(declaim (type u64 *kmem-next*))
(defparameter *kmem-next* +kmem-base+)

(defun kmem-alloc (size align)
  "SIZE bytes of the kernel's range, ALIGN-aligned (a power of two) -> the address, 0 when full"
  (declare (type u64 size align))
  (let* ((a (max align 16)) (p (logand (+ *kmem-next* (- a 1)) (lognot (- a 1)))))
    (declare (type u64 a p))
    (if (> (+ p size) +kmem-end+)
        0
        (progn (setq *kmem-next* (+ p size)) p))))

(defun set-errno (e)
  (declare (type u64 e))
  (mem-write 32 +errno-ea+ e :le)
  e)

;; the guest's clock: *cpu-insns* at 1.6 GHz
(defun guest-usec () (floor *cpu-insns* 1600))
(defun guest-nsec () (floor (* *cpu-insns* 5) 8))

(defhle "libkernel" "__error" () +errno-ea+)
(defhle "libkernel" "sceKernelIsNeoMode" () 0)
(defhle "libkernel" "sceKernelGetCpumode" () 0)
(defhle "libkernel" "sceKernelUsleep" (usec) (setq *cpu-insns* (wrap 64 (+ *cpu-insns* (* usec 1600)))) 0)
(defhle "libkernel" "sceKernelGetProcessTime" () (guest-usec))
(defhle "libkernel" "sceKernelReadTsc" () *cpu-insns*)
(defhle "libkernel" "sceKernelGetTscFrequency" () 1600000000)

;; struct timespec {tv_sec, tv_nsec}, struct timeval {tv_sec, tv_usec}
(defun put-timespec (ea)
  (declare (type u64 ea))
  (let ((ns (guest-nsec)))
    (mem-write 64 ea (floor ns 1000000000) :le)
    (mem-write 64 (+ ea 8) (mod ns 1000000000) :le))
  0)
(defun put-timeval (ea)
  (declare (type u64 ea))
  (let ((us (guest-usec)))
    (mem-write 64 ea (floor us 1000000) :le)
    (mem-write 64 (+ ea 8) (mod us 1000000) :le))
  0)
(defhle "libkernel" "sceKernelClockGettime" (clock tp) (put-timespec tp))
(defhle "libkernel" "clock_gettime" (clock tp) (put-timespec tp))
(defhle "libkernel" "sceKernelGettimeofday" (tv) (put-timeval tv))
(defhle "libkernel" "gettimeofday" (tv tz) (if (= tv 0) 0 (put-timeval tv)))
(defhle "libkernel" "nanosleep" (req rem)
  (setq *cpu-insns* (wrap 64 (+ *cpu-insns* (* 1600 (+ (* 1000000 (mem-read 64 req :le))
                                                        (floor (mem-read 64 (+ req 8) :le) 1000))))))
  0)

;;; ---- memory ---------------------------------------------------------------------------------

(defhle "libkernel" "sceKernelGetDirectMemorySize" () +direct-memory-size+)

;; (start end len align type *out): the range's offset (its address less +kmem-base+)
(defhle "libkernel" "sceKernelAllocateDirectMemory" (start end len align type out)
  (let ((p (kmem-alloc len (if (= align 0) #x4000 align))))
    (if (= p 0)
        #x80020009                       ; SCE_KERNEL_ERROR_EAGAIN
        (progn (mem-write 64 out (- p +kmem-base+) :le) 0))))

;; (*addr len prot flags offset align): mapped where it was allocated
(defhle "libkernel" "sceKernelMapDirectMemory" (addr len prot flags offset align)
  (mem-write 64 addr (+ +kmem-base+ offset) :le)
  0)
(defhle "libkernel" "sceKernelMapNamedDirectMemory" (addr len prot flags offset align)
  (mem-write 64 addr (+ +kmem-base+ offset) :le)
  0)
(defhle "libkernel" "sceKernelReleaseDirectMemory" (start len) 0)
(defhle "libkernel" "sceKernelMunmap" (addr len) 0)

;; (*addr len prot flags): fresh pages
(defhle "libkernel" "sceKernelMapFlexibleMemory" (addr len prot flags)
  (let ((p (kmem-alloc len #x4000)))
    (mem-write 64 addr p :le)
    (if (= p 0) #x8002000C 0)))      ; SCE_KERNEL_ERROR_ENOMEM

;;; ---- files ----------------------------------------------------------------------------------
;;; A descriptor's host handle (+1, 0 when free), its position and its size.

(declaim (type (simple-array u64 (64)) *fd-host* *fd-pos* *fd-size*))
(defparameter *fd-host* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *fd-pos* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *fd-size* (make-array 64 :element-type 'u64 :initial-element 0))

(declaim (type u32 *app-path-len*))
(defparameter *app-path-len* 0)

(defun app-path (path)
  "the host path of guest path PATH ('/app0/x' is the game directory's x) in the staging area -> its
   address; *APP-PATH-LEN* its length"
  (declare (type u64 path))
  (let* ((n (cstr-len (wrap 32 path) 1024)) (buf (stage-alloc 2048)) (skip 0))
    (declare (type u32 n skip))
    (when (and (>= n 5) (bytes= path "/app0")) (setq skip 5))
    (guest-move buf (wrap 32 *game-dir*) *game-dir-len*)
    (guest-move (+ buf *game-dir-len*) (wrap 32 (+ path skip)) (- n skip))
    (setq *app-path-len* (+ *game-dir-len* (- n skip)))
    buf))

(defun file-open (path)
  "open guest path PATH for reading -> a descriptor, or a negative errno"
  (declare (type u64 path))
  (let* ((top *stage-top*) (p (app-path path)) (h (host-file-open p *app-path-len*)) (fd -1))
    (declare (type (signed-byte 32) fd))
    (setq *stage-top* top)
    (if (< h 0)
        -2                               ; ENOENT
        (progn
          (loop for i from +fd-first+ below +max-fds+
                do (when (and (< fd 0) (= (aref *fd-host* i) 0)) (setq fd i)))
          (if (< fd 0)
              (progn (host-file-close h) -24)    ; EMFILE
              (progn (setf (aref *fd-host* fd) (+ h 1) (aref *fd-pos* fd) 0
                           (aref *fd-size* fd) (max 0 (host-file-size h)))
                     fd))))))

(defun fd-ok (fd) (declare (type u64 fd)) (and (< fd +max-fds+) (/= (aref *fd-host* fd) 0)))

(defun file-read (fd buf n off)
  "N bytes of FD at OFF into BUF -> the bytes read"
  (declare (type u64 fd buf n off))
  (let ((r (host-file-read (wrap 32 (- (aref *fd-host* fd) 1)) off (wrap 32 buf) (wrap 32 (min n #xFFFFFFFF)))))
    (if (< r 0) 0 r)))

;; the kernel's errors: SCE_KERNEL_ERROR_ base 0x80020000 + errno
(defun kerr (e) (declare (type (signed-byte 32) e)) (+ #x80020000 (- e)))

(defhle "libkernel" "sceKernelOpen" (path flags mode)
  (let ((fd (file-open path))) (if (< fd 0) (kerr fd) fd)))
(defhle "libkernel" "sceKernelClose" (fd)
  (if (fd-ok fd)
      (progn (host-file-close (wrap 32 (- (aref *fd-host* fd) 1))) (setf (aref *fd-host* fd) 0) 0)
      (kerr -9)))
(defhle "libkernel" "sceKernelRead" (fd buf n)
  (if (fd-ok fd)
      (let ((r (file-read fd buf n (aref *fd-pos* fd))))
        (setf (aref *fd-pos* fd) (+ (aref *fd-pos* fd) r))
        r)
      (kerr -9)))
(defhle "libkernel" "sceKernelPread" (fd buf n off)
  (if (fd-ok fd) (file-read fd buf n off) (kerr -9)))
(defhle "libkernel" "sceKernelLseek" (fd off whence)
  (if (fd-ok fd)
      (let ((p (case whence (0 off) (1 (+ (aref *fd-pos* fd) off)) (t (+ (aref *fd-size* fd) off)))))
        (setf (aref *fd-pos* fd) (wrap 64 p))
        (wrap 64 p))
      (kerr -9)))
(defhle "libkernel" "sceKernelWrite" (fd buf n)
  ;; the standard output and error: the console
  (if (or (= fd 1) (= fd 2)) (progn (host-write-bytes (wrap 32 buf) (wrap 32 n)) n) (kerr -9)))

;; struct stat (FreeBSD's, the PS4's): st_mode at 8 (u16), st_size at 72 (s64)
(defun put-stat (st size)
  (declare (type u64 st size))
  (guest-zero (wrap 32 st) 120)
  (mem-write 16 (+ st 8) #o100444 :le)
  (mem-write 64 (+ st 72) size :le)
  (mem-write 32 (+ st 88) #x4000 :le)
  0)
(defhle "libkernel" "sceKernelFstat" (fd st)
  (if (fd-ok fd) (put-stat st (aref *fd-size* fd)) (kerr -9)))
(defhle "libkernel" "sceKernelStat" (path st)
  (let ((fd (file-open path)))
    (if (< fd 0)
        (kerr fd)
        (let ((size (aref *fd-size* fd)))
          (host-file-close (wrap 32 (- (aref *fd-host* fd) 1)))
          (setf (aref *fd-host* fd) 0)
          (put-stat st size)))))
(defhle "libkernel" "sceKernelMkdir" (path mode) (kerr -30))   ; EROFS
(defhle "libkernel" "sceKernelUnlink" (path) (kerr -30))

;;; ---- one thread -------------------------------------------------------------------------------
;;; The main thread is 1. Mutexes, read-write locks and condition variables are words the
;;; guest owns: with one thread, taking one always succeeds.

(defconstant +main-thread+ 1)
(defconstant +max-threads+ 64)
(declaim (type (simple-array u64 (64)) *thr-entry* *thr-arg*) (type u32 *thr-count*))
(defparameter *thr-entry* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *thr-arg* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *thr-count* 2)

(defmacro defhle-ok (lib &rest names)
  `(progn ,@(mapcar (lambda (n) `(defhle ,lib ,n () 0)) names)))

(defhle-ok "libkernel"
  "scePthreadMutexattrInit" "scePthreadMutexattrDestroy" "scePthreadMutexattrSettype"
  "scePthreadMutexattrSetprotocol" "scePthreadMutexInit" "scePthreadMutexDestroy" "scePthreadMutexLock"
  "scePthreadMutexUnlock" "scePthreadMutexTrylock" "scePthreadCondInit" "scePthreadCondDestroy"
  "scePthreadCondSignal" "scePthreadCondBroadcast" "scePthreadCondWait" "scePthreadCondTimedwait"
  "scePthreadRwlockInit" "scePthreadRwlockDestroy" "scePthreadRwlockRdlock" "scePthreadRwlockWrlock"
  "scePthreadRwlockUnlock" "scePthreadRwlockTryrdlock" "scePthreadRwlockTrywrlock"
  "scePthreadAttrInit" "scePthreadAttrDestroy" "scePthreadAttrSetstacksize" "scePthreadAttrSetdetachstate"
  "scePthreadAttrSetschedparam" "scePthreadAttrSetschedpolicy" "scePthreadAttrSetinheritsched"
  "scePthreadAttrSetaffinity" "scePthreadSetaffinity" "scePthreadSetprio" "scePthreadYield" "scePthreadRename"
  "pthread_mutexattr_init" "pthread_mutexattr_destroy" "pthread_mutexattr_settype" "pthread_mutex_init"
  "pthread_mutex_destroy" "pthread_mutex_lock" "pthread_mutex_unlock" "pthread_mutex_trylock"
  "pthread_cond_init" "pthread_cond_destroy" "pthread_cond_signal" "pthread_cond_broadcast"
  "pthread_cond_wait" "pthread_cond_timedwait" "pthread_condattr_init" "pthread_condattr_destroy"
  "pthread_rwlock_init" "pthread_rwlock_destroy" "pthread_rwlock_rdlock" "pthread_rwlock_wrlock"
  "pthread_rwlock_unlock" "pthread_rwlock_tryrdlock" "pthread_rwlock_trywrlock"
  "pthread_attr_init" "pthread_attr_destroy" "pthread_attr_setstacksize" "pthread_attr_setdetachstate"
  "pthread_attr_setschedparam" "pthread_setschedparam" "pthread_rename_np" "pthread_setprio"
  "sched_yield" "pthread_yield")

(defhle "libkernel" "scePthreadSelf" () +main-thread+)
(defhle "libkernel" "pthread_self" () +main-thread+)
(defhle "libkernel" "scePthreadEqual" (a b) (b2i (= a b)))
(defhle "libkernel" "pthread_equal" (a b) (b2i (= a b)))
(defhle "libkernel" "scePthreadGetprio" (thr prio) (mem-write 32 prio 700 :le) 0)
(defhle "libkernel" "scePthreadGetaffinity" (thr mask) (mem-write 64 mask #xFF :le) 0)
(defhle "libkernel" "sched_get_priority_max" (policy) 256)
(defhle "libkernel" "sched_get_priority_min" (policy) 767)

(defun thread-new (out entry arg)
  "record a created thread (it does not run yet) -> 0, *OUT its id"
  (declare (type u64 out entry arg))
  (let ((t1 *thr-count*))
    (when (< t1 +max-threads+)
      (setf (aref *thr-entry* t1) entry (aref *thr-arg* t1) arg)
      (setq *thr-count* (+ t1 1)))
    (say 1 "kernel: thread " (udec t1) " created at " (hex entry 8) " (not run)")
    (mem-write 64 out t1 :le)
    0))
;; (*thread attr entry arg name)
(defhle "libkernel" "scePthreadCreate" (out attr entry arg name) (thread-new out entry arg))
(defhle "libkernel" "pthread_create_name_np" (out attr entry arg name) (thread-new out entry arg))
(defhle "libkernel" "pthread_create" (out attr entry arg) (thread-new out entry arg))

;; thread-specific data: keys 1..255, values for the one thread
(declaim (type (simple-array u64 (256)) *tsd*) (type u32 *tsd-keys*))
(defparameter *tsd* (make-array 256 :element-type 'u64 :initial-element 0))
(defparameter *tsd-keys* 1)
(defhle "libkernel" "pthread_key_create" (key dtor)
  (mem-write 32 key *tsd-keys* :le)
  (setq *tsd-keys* (min 255 (+ *tsd-keys* 1)))
  0)
(defhle "libkernel" "pthread_key_delete" (key) 0)
(defhle "libkernel" "pthread_getspecific" (key) (aref *tsd* (logand key 255)))
(defhle "libkernel" "pthread_setspecific" (key v) (setf (aref *tsd* (logand key 255)) v) 0)

;;; ---- modules ----------------------------------------------------------------------------------

;; (tls_index*): module id (link.lisp's: index + 1) and offset -> the variable's address in the
;; static TLS block below the thread pointer (variant II, [DREPPER-TLS])
(defhle "libkernel" "__tls_get_addr" (ti)
  (let ((m (mem-read 64 ti :le)) (off (mem-read 64 (+ ti 8) :le)))
    (if (or (= m 0) (> m *mod-count*))
        0
        (wrap 64 (+ (- (isa.x86:x86-fsbase cpu) (aref *mod-tls-offset* (- m 1))) off)))))

;; (path argc argv flags opt *result): load the module (a game's: /app0/...), link it, start it ->
;; its id (the module's index + 1). The start runs as guest code after this call: the HLE returns
;; into it, with _kit_start_done as its return address, which then returns the id to the caller
;; (the stack: the start's address, the done thunk, a pad keeping the start's entry aligned).
(declaim (type u64 *start-id*))
(defparameter *start-id* 0)

(defhle "kit" "_kit_start_done" ()
  (cpu-pop)                              ; the pad
  *start-id*)

(defhle "libkernel" "sceKernelLoadStartModule" (path argc argv flags opt res)
  (let* ((top *stage-top*) (p (app-path path)) (m (module-load p *app-path-len*)))
    (setq *stage-top* top)
    (if (< m 0)
        (progn (say 1 "kernel: no module " (text (wrap 32 path) (cstr-len (wrap 32 path) 256))) #x80020002)
        (let* ((mm (wrap 32 m)) (a (module-start-addr mm)))
          (module-say mm)
          (link-module mm)
          (say 1 "orbis: start " (text (wrap 32 (aref *mod-name* mm)) (aref *mod-namelen* mm)) " at " (hex a 8))
          (setq *start-id* (+ mm 1))
          (cpu-push 0)
          (cpu-push (+ +thunk-base+ (* 16 (hle-resolve 0 (orbis-nid "_kit_start_done")))))
          (cpu-push a)
          (setf (gpr 7) argc (gpr 6) argv (gpr 2) 0)
          0))))

;; (handles* n *count): the loaded modules' ids
(defhle "libkernel" "sceKernelGetModuleList" (out n count)
  (let ((k (min n *mod-count*)))
    (dotimes (i k) (mem-write 32 (+ out (* 4 i)) (+ i 1) :le))
    (mem-write 64 count k :le)
    0))

;; (handle symbol *addr): the address module HANDLE - 1 exports for SYMBOL's NID
(defhle "libkernel" "sceKernelDlsym" (handle sym out)
  (let ((m (- handle 1)) (nid (nid-of sym (cstr-len (wrap 32 sym) 240))) (r 0))
    (declare (type u64 r))
    (when (< m *mod-count*)
      (let ((mm (wrap 32 m)))
        (dotimes (i (floor (aref *mod-symsz* mm) (guest-sizeof oelf-sym)))
          (let* ((s (module-sym mm i)) (name (+ (aref *mod-strtab* mm) (guest-ref oelf-sym name s))))
            (when (and (= r 0) (/= (guest-ref oelf-sym value s) 0) (/= (ash (guest-ref oelf-sym info s) -4) 0)
                       (= (cstr-len (wrap 32 name) 11) 11) (= (nid-decode name) nid))
              (setq r (+ (aref *mod-base* mm) (guest-ref oelf-sym value s))))))))
    (if (= r 0)
        (progn (say 1 "kernel: dlsym found nothing for " (text (wrap 32 sym) (cstr-len (wrap 32 sym) 240)))
               #x80020002)
        (progn (mem-write 64 out r :le) 0))))
