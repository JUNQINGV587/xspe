;;;; lv2.lisp - LV2 syscalls: process, tty, time, memory, PPU threads, lwmutex.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The PPU's sc runs (lv2-syscall cpu) (dispatch.lisp), which calls the
;;;; DEFLV2 of the number in r11. Threads here are state only: the table
;;;; records what LV2 knows about each PPU thread; running them is the
;;;; scheduler's job (not yet written), which polls *HLE-STOP*.

;;; ---- run-loop requests ---------------------------------------------------------

(in-package :lps3.hle)

(defconstant hle-stop-none 0)
(defconstant hle-stop-thread 1)    ; the current PPU thread exited
(defconstant hle-stop-process 2)   ; the process exited

(declaim (type (unsigned-byte 32) *hle-stop*))
(defparameter *hle-stop* 0)

(defun hle-process-exit (status)
  (declare (type (signed-byte 32) status))
  (setq *hle-stop* hle-stop-process)
  (host-process-exit status))

;;; ---- process -------------------------------------------------------------------

(deflv2 1 "sys_process_getpid" ()
  1)

(deflv2 22 "_sys_process_exit" ((status s32) (arg2 u32) (arg3 u32))
  (:returns void)
  (hle-process-exit status))

(deflv2-todo
  (3 "sys_process_exit3")
  (25 "sys_process_get_sdk_version")
  (26 "_sys_process_exit2")
  (30 "_sys_process_get_paramsfo"))

;;; ---- tty -----------------------------------------------------------------------

(deflv2 403 "sys_tty_write" ((ch s32) (buf u32) (len u32) (pwritelen u32))
  (if (or (< ch 0) (> ch 15))
      cell_einval
      (let ((n (if (and (< len #x80000000) (> len 0)) (host-tty-write ch buf len) 0)))
        (when (/= pwritelen 0) (mem-write 32 pwritelen n))
        cell_ok)))

(deflv2-todo (402 "sys_tty_read"))

;;; ---- time ----------------------------------------------------------------------

(defconstant timebase-frequency 79800000)

(deflv2 145 "sys_time_get_current_time" ((sec u32) (nsec u32))
  (if (or (= sec 0) (= nsec 0))
      cell_efault
      (let ((us (host-time-usec 1)))
        (mem-write 64 sec (floor us 1000000))
        (mem-write 64 nsec (* 1000 (mod us 1000000)))
        cell_ok)))

(deflv2 147 "sys_time_get_timebase_frequency" ()
  (:returns u64)
  timebase-frequency)

(deflv2-todo (144 "sys_time_get_timezone"))

;;; ---- memory --------------------------------------------------------------------

(defconstant sys_memory_page_size_64k #x200)
(defconstant sys_memory_page_size_1m #x400)

(define-guest-struct sys-memory-info
  (total-user-memory u32)
  (available-user-memory u32))

(deflv2 348 "sys_memory_allocate" ((size u64) (flags u64) (alloc-addr u32))
  (let ((align (cond ((or (= flags 0) (= flags sys_memory_page_size_1m)) #x100000)
                     ((= flags sys_memory_page_size_64k) #x10000)
                     (t 0))))
    (cond ((= size 0) cell_ealign)
          ((= align 0) cell_einval)
          ((/= (mod size align) 0) cell_ealign)
          ((> size (- (arena-size *user-arena*) (arena-used-bytes *user-arena*))) cell_enomem)
          ((= alloc-addr 0) cell_efault)
          (t (let ((a (arena-alloc *user-arena* size align)))
               (cond ((= a 0) cell_enomem)
                     (t (mem-write 32 alloc-addr a) cell_ok)))))))

(deflv2 349 "sys_memory_free" ((addr u32))
  (if (= (arena-free *user-arena* addr) 0) cell_einval cell_ok))

(deflv2 352 "sys_memory_get_user_memory_size" ((mem-info u32))
  (if (= mem-info 0)
      cell_efault
      (progn
        (guest-set sys-memory-info total-user-memory mem-info (arena-size *user-arena*))
        (guest-set sys-memory-info available-user-memory mem-info
                   (- (arena-size *user-arena*) (arena-used-bytes *user-arena*)))
        cell_ok)))

(deflv2-todo
  (324 "sys_memory_container_create")
  (325 "sys_memory_container_destroy")
  (330 "sys_mmapper_allocate_address")
  (350 "sys_memory_allocate_from_container")
  (351 "sys_memory_get_page_attribute")
  (353 "sys_memory_get_user_memory_stat"))

;;; ---- PPU threads -----------------------------------------------------------------

(defconstant ppu-thread-max 64)
(defconstant ppu-thread-id-base #x01000000)
(defconstant thread-free 0)
(defconstant thread-created 1)     ; created, not started
(defconstant thread-runnable 2)
(defconstant thread-exited 3)

(define-guest-struct ppu-thread-param
  (entry u32)                      ; the entry function's OPD
  (tls u32))

(declaim (type (simple-array (unsigned-byte 8) (64)) *thr-state*)
         (type (simple-array (unsigned-byte 32) (64)) *thr-entry* *thr-tls* *thr-stack* *thr-stack-size*)
         (type (simple-array (unsigned-byte 64) (64)) *thr-arg* *thr-exit*)
         (type (simple-array (signed-byte 32) (64)) *thr-prio*)
         (type (unsigned-byte 32) *thr-current*))
(defparameter *thr-state* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *thr-entry* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-tls* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-stack* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-stack-size* (make-array 64 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *thr-arg* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-exit* (make-array 64 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *thr-prio* (make-array 64 :element-type '(signed-byte 32) :initial-element 0))
(defparameter *thr-current* 0)

(defun ppu-thread-reset ()
  (dotimes (i ppu-thread-max)
    (setf (aref *thr-state* i) thread-free (aref *thr-entry* i) 0 (aref *thr-tls* i) 0
          (aref *thr-stack* i) 0 (aref *thr-stack-size* i) 0 (aref *thr-arg* i) 0
          (aref *thr-exit* i) 0 (aref *thr-prio* i) 0))
  (setq *thr-current* 0))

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

(defun ppu-thread-current-id ()
  (+ ppu-thread-id-base *thr-current*))

(defun hle-init-main-thread (entry stack stack-size prio)
  "Enter the process's main thread (slot 0) as the running thread. The
   loader calls this with the main thread's entry OPD and stack."
  (declare (type (unsigned-byte 32) entry stack stack-size) (type (signed-byte 32) prio))
  (ppu-thread-reset)
  (setf (aref *thr-state* 0) thread-runnable (aref *thr-entry* 0) entry
        (aref *thr-stack* 0) stack (aref *thr-stack-size* 0) stack-size
        (aref *thr-prio* 0) prio)
  (ppu-thread-current-id))

(defun ppu-thread-setup-cpu (cpu slot)
  "Initial registers of the thread in SLOT, for the scheduler: PC from the
   entry OPD, TOC, the argument in r3, the stack pointer below a 0x70-byte
   frame at the stack top, LR 0 (returning from the entry function is not
   modelled yet: TODO an exit trampoline)."
  (declare (type ppu cpu) (type (unsigned-byte 32) slot))
  (let ((opd (aref *thr-entry* slot)))
    (setf (ppu-pc cpu) (mem-read 32 opd)
          (ppu-npc cpu) (mem-read 32 opd)
          (aref (ppu-gpr cpu) 2) (mem-read 32 (+ opd 4))
          (aref (ppu-gpr cpu) 3) (aref *thr-arg* slot)
          (aref (ppu-gpr cpu) 1) (- (+ (aref *thr-stack* slot) (aref *thr-stack-size* slot)) #x70)
          (ppu-lr cpu) 0)
    nil))

(deflv2 52 "_sys_ppu_thread_create"
    ((thread-id u32) (param u32) (arg u64) (unk u64) (prio s32) (stacksize u64)
     (flags u64) (threadname u32))
  (let ((slot (ppu-thread-free-slot))
        (size (max #x4000 (logand (+ (min stacksize #x10000000) #xFFF) (lognot #xFFF)))))
    (cond ((or (= param 0) (= thread-id 0)) cell_efault)
          ((or (< prio 0) (> prio 3071)) cell_einval)
          ((= slot ppu-thread-max) cell_eagain)
          (t
           (let ((stack (arena-alloc *stack-arena* size #x1000)))
             (cond ((= stack 0) cell_enomem)
                   (t
                    (setf (aref *thr-state* slot) thread-created
                          (aref *thr-entry* slot) (guest-ref ppu-thread-param entry param)
                          (aref *thr-tls* slot) (guest-ref ppu-thread-param tls param)
                          (aref *thr-arg* slot) arg
                          (aref *thr-prio* slot) prio
                          (aref *thr-stack* slot) stack
                          (aref *thr-stack-size* slot) size
                          (aref *thr-exit* slot) 0)
                    (mem-write 64 thread-id (+ ppu-thread-id-base slot))
                    cell_ok)))))))

(deflv2 53 "sys_ppu_thread_start" ((thread-id u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((/= (aref *thr-state* slot) thread-created) cell_ebusy)
          ;; TODO: hand the thread to the scheduler
          (t (setf (aref *thr-state* slot) thread-runnable) cell_ok))))

(deflv2 41 "_sys_ppu_thread_exit" ((errorcode u64))
  (:returns void)
  (setf (aref *thr-state* *thr-current*) thread-exited
        (aref *thr-exit* *thr-current*) errorcode)
  (setq *hle-stop* hle-stop-thread))

(deflv2 43 "sys_ppu_thread_yield" ()
  cell_ok)

(deflv2 44 "sys_ppu_thread_join" ((thread-id u32) (vptr u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((= slot *thr-current*) cell_edeadlk)
          ((= (aref *thr-state* slot) thread-exited)
           (when (/= vptr 0) (mem-write 64 vptr (aref *thr-exit* slot)))
           (arena-free *stack-arena* (aref *thr-stack* slot))
           (setf (aref *thr-state* slot) thread-free)
           cell_ok)
          ;; TODO: block until the thread exits (needs the scheduler)
          (t cell_ebusy))))

(deflv2 48 "sys_ppu_thread_get_priority" ((thread-id u32) (prio u32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((= prio 0) cell_efault)
          (t (mem-write 32 prio (aref *thr-prio* slot)) cell_ok))))

(deflv2 47 "sys_ppu_thread_set_priority" ((thread-id u32) (prio s32))
  (let ((slot (ppu-thread-slot thread-id)))
    (cond ((= slot ppu-thread-max) cell_esrch)
          ((or (< prio 0) (> prio 3071)) cell_einval)
          (t (setf (aref *thr-prio* slot) prio) cell_ok))))

(deflv2-todo
  (45 "sys_ppu_thread_detach")
  (46 "sys_ppu_thread_get_join_state")
  (49 "sys_ppu_thread_get_stack_information")
  (56 "sys_ppu_thread_rename"))

;;; ---- lwmutex (the kernel side) ----------------------------------------------------
;;;; The user side (sysPrxForUser, prx4user.lisp) only enters the kernel
;;;; when a lwmutex is contended; without a scheduler that path is a TODO.

(defconstant sys_sync_fifo 1)
(defconstant sys_sync_priority 2)
(defconstant sys_sync_priority_inherit 3)
(defconstant sys_sync_retry 4)
(defconstant sys_sync_recursive #x10)
(defconstant sys_sync_not_recursive #x20)
(defconstant lv2-lwmutex-id-base #x95000000)

(declaim (type (unsigned-byte 32) *lwmutex-next-id*))
(defparameter *lwmutex-next-id* 0)

(deflv2 95 "_sys_lwmutex_create"
    ;; has-name is a flag word (sysPrxForUser passes #x80000001), not a count
    ((lwmutex-id u32) (protocol u32) (control u32) (has-name u32) (name u64))
  (cond ((not (or (= protocol sys_sync_fifo) (= protocol sys_sync_priority) (= protocol sys_sync_retry)))
         cell_einval)
        ((= lwmutex-id 0) cell_efault)
        (t (setq *lwmutex-next-id* (wrap 24 (+ *lwmutex-next-id* 1)))
           (mem-write 32 lwmutex-id (+ lv2-lwmutex-id-base *lwmutex-next-id*))
           cell_ok)))

(deflv2 96 "_sys_lwmutex_destroy" ((lwmutex-id u32))
  cell_ok)

(deflv2-todo
  (97 "_sys_lwmutex_lock")
  (98 "_sys_lwmutex_unlock")
  (99 "_sys_lwmutex_trylock")
  (117 "_sys_lwmutex_unlock2"))
