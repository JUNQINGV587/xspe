;;;; prx4user.lisp - sysPrxForUser: TLS, lwmutex, threads, process, time, libc bits.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; sysPrxForUser is the user-space half of LV2 that every PPU executable
;;;; imports. Its functions run in the caller's thread and enter the kernel
;;;; (the DEFLV2 bodies of lv2.lisp) where the real library makes a syscall.

;;; ---- TLS -------------------------------------------------------------------------
;;;; A thread's TLS block: a 0x30-byte system area, then the TLS image
;;;; (PT_TLS file bytes), then zeros up to the PT_TLS memory size. r13 points
;;;; 0x7000 bytes past the start of the image. Blocks come from one 256 KiB
;;;; area (up to 64 of them) or, beyond it, from the HLE arena.

(in-package :lps3.hle)

(defconstant tls-system-area #x30)
(defconstant tls-r13-bias #x7000)
(defconstant tls-area-size #x40000)

(declaim (type (unsigned-byte 32) *tls-image* *tls-file* *tls-zero* *tls-size* *tls-area* *tls-max*)
         (type (simple-array (unsigned-byte 8) (64)) *tls-map*))
(defparameter *tls-image* 0)   ; guest address of the TLS image
(defparameter *tls-file* 0)    ; bytes of the image
(defparameter *tls-zero* 0)    ; zero-filled bytes after it
(defparameter *tls-size* 0)    ; bytes per thread, system area included
(defparameter *tls-area* 0)    ; first block of the area
(defparameter *tls-max* 0)     ; blocks in the area
(defparameter *tls-map* (make-array 64 :element-type '(unsigned-byte 8) :initial-element 0))

(defun tls-reset ()
  (setq *tls-image* 0 *tls-file* 0 *tls-zero* 0 *tls-size* 0 *tls-area* 0 *tls-max* 0)
  (dotimes (i 64) (setf (aref *tls-map* i) 0)))

(defun tls-alloc ()
  "a fresh TLS block for a thread: -> the address of its system area"
  (let ((addr 0))
    (declare (type (unsigned-byte 32) addr))
    (dotimes (i *tls-max*)
      (when (and (= addr 0) (= (aref *tls-map* i) 0))
        (setf (aref *tls-map* i) 1)
        (setq addr (+ *tls-area* (* i *tls-size*)))))
    (when (= addr 0)
      (setq addr (hle-alloc *tls-size* 16)))
    (when (/= addr 0)
      (guest-fill addr tls-system-area 0)
      (guest-copy (+ addr tls-system-area) *tls-image* *tls-file*)
      (guest-fill (+ addr tls-system-area *tls-file*) *tls-zero* 0))
    addr))

(defun tls-r13 (block)
  (declare (type (unsigned-byte 32) block))
  (if (= block 0) 0 (+ block tls-system-area tls-r13-bias)))

(defhle "sysPrxForUser" "sys_initialize_tls"
    ((main-thread-id u64) (tls-seg-addr u32) (tls-seg-size u32) (tls-mem-size u32))
  (:returns void)
  ;; a second call (r13 already set) does nothing
  (when (= (hle-gpr cpu 13) 0)
    (setq *tls-image* tls-seg-addr
          *tls-file* tls-seg-size
          *tls-zero* (wrap 32 (- tls-mem-size tls-seg-size))
          *tls-size* (+ tls-mem-size tls-system-area))
    (setq *tls-area* (hle-alloc tls-area-size #x10000))
    (setq *tls-max* (if (= *tls-area* 0) 0 (min 64 (floor tls-area-size *tls-size*))))
    (setf (hle-gpr cpu 13) (tls-r13 (tls-alloc)))
    ;; TODO: the atexit lwmutex and the SPU printf callbacks
    nil))

(defhle-todo "sysPrxForUser" "__tls_get_addr")

;;; ---- time and process ---------------------------------------------------------------

(defhle "sysPrxForUser" "sys_time_get_system_time" ()
  (:returns u64)
  (host-time-usec 0))

(defhle "sysPrxForUser" "sys_process_exit" ((status s32))
  (:returns void)
  ;; TODO: run the atexit handlers first
  (hle-process-exit status))

(defhle "sysPrxForUser" "sys_process_is_stack" ((p u32))
  (if (= (ash p -28) #xD) 1 0))

(defhle-todo "sysPrxForUser"
  "_sys_process_atexitspawn" "_sys_process_at_Exitspawn" "sys_process_spawn"
  "sys_game_process_exitspawn" "sys_game_process_exitspawn2" "sys_prx_exitspawn_with_level")

;;; ---- lwmutex -------------------------------------------------------------------------
;;;; The 24-byte sys_lwmutex_t lives in guest memory; an uncontended lock
;;;; never enters the kernel.

(define-guest-struct sys-lwmutex
  (owner u32) (waiter u32) (attribute u32) (recursive-count u32) (sleep-queue u32) (pad u32))

(define-guest-struct sys-lwmutex-attribute
  (protocol u32) (recursive u32) (name u64))

(defconstant lwmutex-free #xFFFFFFFF)
(defconstant lwmutex-dead #xFFFFFFFE)
(defconstant lwmutex-reserved #xFFFFFFFD)

(defhle "sysPrxForUser" "sys_lwmutex_create" ((lwmutex u32) (attr u32))
  (let ((recursive (guest-ref sys-lwmutex-attribute recursive attr))
        (protocol (guest-ref sys-lwmutex-attribute protocol attr)))
    (cond ((not (or (= recursive sys_sync_recursive) (= recursive sys_sync_not_recursive))) cell_einval)
          ((not (or (= protocol sys_sync_fifo) (= protocol sys_sync_retry) (= protocol sys_sync_priority)))
           cell_einval)
          (t
           (let ((r (call-lv2 "_sys_lwmutex_create" cpu
                              (+ lwmutex (guest-offset sys-lwmutex sleep-queue))
                              protocol lwmutex #x80000001
                              (guest-ref sys-lwmutex-attribute name attr))))
             (when (= r cell_ok)
               (guest-set sys-lwmutex owner lwmutex lwmutex-free)
               (guest-set sys-lwmutex waiter lwmutex 0)
               (guest-set sys-lwmutex attribute lwmutex (logior recursive protocol))
               (guest-set sys-lwmutex recursive-count lwmutex 0))
             r)))))

(defun lwmutex-take (cpu lwmutex)
  "-> CELL_OK when taken, CELL_EBUSY when another thread holds it, else an error"
  (declare (type ppu cpu) (type (unsigned-byte 32) lwmutex) (ignorable cpu))
  (let ((tid (ppu-thread-current-id))
        (owner (guest-ref sys-lwmutex owner lwmutex)))
    (cond ((= owner lwmutex-free)
           (guest-set sys-lwmutex owner lwmutex tid)
           (guest-set sys-lwmutex recursive-count lwmutex 1)
           cell_ok)
          ((= owner tid)
           (let ((count (guest-ref sys-lwmutex recursive-count lwmutex)))
             (cond ((not (logtest (guest-ref sys-lwmutex attribute lwmutex) sys_sync_recursive))
                    cell_edeadlk)
                   ((= count #xFFFFFFFF) cell_ekresource)
                   (t (guest-set sys-lwmutex recursive-count lwmutex (+ count 1)) cell_ok))))
          ((= owner lwmutex-dead) cell_einval)
          (t cell_ebusy))))

(defhle "sysPrxForUser" "sys_lwmutex_lock" ((lwmutex u32) (timeout u64))
  (let ((r (lwmutex-take cpu lwmutex)))
    (when (= r cell_ebusy)
      ;; TODO: sleep in _sys_lwmutex_lock until the owner unlocks (scheduler)
      (host-hle-log hle-log-todo "sysPrxForUser" "sys_lwmutex_lock (contended)" (nid "sys_lwmutex_lock")))
    r))

(defhle "sysPrxForUser" "sys_lwmutex_trylock" ((lwmutex u32))
  (lwmutex-take cpu lwmutex))

(defhle "sysPrxForUser" "sys_lwmutex_unlock" ((lwmutex u32))
  (let ((count (guest-ref sys-lwmutex recursive-count lwmutex)))
    (cond ((/= (guest-ref sys-lwmutex owner lwmutex) (ppu-thread-current-id)) cell_eperm)
          ((> count 1) (guest-set sys-lwmutex recursive-count lwmutex (- count 1)) cell_ok)
          (t
           (guest-set sys-lwmutex recursive-count lwmutex 0)
           (guest-set sys-lwmutex owner lwmutex lwmutex-free)
           ;; TODO: wake a waiter through _sys_lwmutex_unlock (scheduler)
           cell_ok))))

(defhle "sysPrxForUser" "sys_lwmutex_destroy" ((lwmutex u32))
  (let ((owner (guest-ref sys-lwmutex owner lwmutex)))
    (cond ((= owner lwmutex-dead) cell_einval)
          ((/= owner lwmutex-free) cell_ebusy)
          (t (guest-set sys-lwmutex owner lwmutex lwmutex-dead)
             (call-lv2 "_sys_lwmutex_destroy" cpu (guest-ref sys-lwmutex sleep-queue lwmutex))))))

;;; ---- spinlocks: a word holding 0 when free, the owner's thread id when held -------

(defhle "sysPrxForUser" "sys_spinlock_initialize" ((lock u32))
  (:returns void)
  (mem-write 32 lock 0))

(defhle "sysPrxForUser" "sys_spinlock_trylock" ((lock u32))
  (if (= (mem-read 32 lock) 0)
      (progn (mem-write 32 lock (ppu-thread-current-id)) cell_ok)
      cell_ebusy))

(defhle "sysPrxForUser" "sys_spinlock_lock" ((lock u32))
  (:returns void)
  ;; TODO: spin (yield to the scheduler) while another thread holds it
  (when (= (mem-read 32 lock) 0) (mem-write 32 lock (ppu-thread-current-id))))

(defhle "sysPrxForUser" "sys_spinlock_unlock" ((lock u32))
  (:returns void)
  (mem-write 32 lock 0))

;;; ---- PPU threads ------------------------------------------------------------------------

(defconstant sys_ppu_thread_create_joinable 1)
(defconstant sys_ppu_thread_create_interrupt 2)

(declaim (type (unsigned-byte 32) *prx-scratch*))
(defparameter *prx-scratch* 0)   ; 16 bytes of HLE memory for syscall arguments

(defun prx-scratch ()
  (when (= *prx-scratch* 0) (setq *prx-scratch* (hle-alloc 16 16)))
  *prx-scratch*)

(defhle "sysPrxForUser" "sys_ppu_thread_create"
    ((thread-id u32) (entry u32) (arg u64) (prio s32) (stacksize u32) (flags u64) (threadname u32))
  (let ((param (prx-scratch))
        (tls (tls-alloc)))
    (guest-set ppu-thread-param entry param entry)
    (guest-set ppu-thread-param tls param (tls-r13 tls))
    (let ((r (call-lv2 "_sys_ppu_thread_create" cpu thread-id param arg 0 prio stacksize flags threadname)))
      (cond ((/= r cell_ok) r)
            ((logtest flags sys_ppu_thread_create_interrupt) cell_ok)
            (t (call-lv2 "sys_ppu_thread_start" cpu (mem-read 64 thread-id)))))))

(defhle "sysPrxForUser" "sys_ppu_thread_get_id" ((thread-id u32))
  (if (= thread-id 0)
      cell_efault
      (progn (mem-write 64 thread-id (ppu-thread-current-id)) cell_ok)))

(defhle "sysPrxForUser" "sys_ppu_thread_exit" ((val u64))
  (:returns void)
  ;; TODO: the thread's atexit handlers
  (call-lv2 "_sys_ppu_thread_exit" cpu val))

(defhle-todo "sysPrxForUser" "sys_ppu_thread_once" "sys_ppu_thread_register_atexit"
  "sys_ppu_thread_unregister_atexit")

;;; ---- libc pieces -------------------------------------------------------------------------

(defhle "sysPrxForUser" "_sys_memset" ((dst u32) (value s32) (size u32))
  (:returns u32)
  (guest-fill dst size (wrap 8 value))
  dst)

(defhle "sysPrxForUser" "_sys_memcpy" ((dst u32) (src u32) (size u32))
  (:returns u32)
  (guest-copy dst src size)
  dst)

(defhle "sysPrxForUser" "_sys_strlen" ((str u32))
  (:returns u32)
  (guest-strnlen str #xFFFFFFFF))

(defhle-todo "sysPrxForUser"
  "_sys_printf" "_sys_sprintf" "_sys_snprintf" "_sys_vsnprintf" "_sys_vsprintf"
  "_sys_malloc" "_sys_free" "_sys_memalign" "_sys_heap_create_heap" "_sys_heap_malloc"
  "_sys_strcmp" "_sys_strncmp" "_sys_strcpy" "_sys_strncpy" "_sys_strcat"
  "sys_prx_load_module" "sys_prx_start_module" "sys_prx_stop_module" "sys_prx_unload_module"
  "sys_prx_register_library" "sys_prx_get_module_list"
  "_sys_spu_printf_initialize" "_sys_spu_printf_finalize")
