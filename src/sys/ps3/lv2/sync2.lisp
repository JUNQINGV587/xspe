;;;; sync2.lisp - cellSync2: mutexes and semaphores without contention (scaffold).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The 128-byte objects hold this implementation's state (big-endian):
;;;;   mutex      +0 magic "SY2M", +4 lock count, +8 recursive (u8)
;;;;   semaphore  +0 magic "SY2S", +4 count (s32)
;;;; The waiter buffers the games allocate (EstimateBufferSize: 128 bytes
;;;; per waiter) are not used. Uncontended operations complete; an
;;;; operation that has to wait for another thread cannot yet (TODO: block
;;;; through the scheduler) and fails with CELL_SYNC2_ERROR_DEADLK after
;;;; logging it. Conditions and queues are TODO.

(in-package :sys.ps3.lv2)

(defconstant cell_sync2_error_again #x80410C01)
(defconstant cell_sync2_error_inval #x80410C02)
(defconstant cell_sync2_error_nomem #x80410C04)
(defconstant cell_sync2_error_deadlk #x80410C08)
(defconstant cell_sync2_error_perm #x80410C09)
(defconstant cell_sync2_error_busy #x80410C0A)
(defconstant cell_sync2_error_stat #x80410C0F)
(defconstant cell_sync2_error_align #x80410C10)
(defconstant cell_sync2_error_null_pointer #x80410C11)

;; PPU thread, PPU fiber, SPURS task, SPURS job, SPURS job-queue job
(defconstant sync2-all-thread-types #x010F)
(defconstant sync2-mutex-magic #x5359324D)       ; "SY2M"
(defconstant sync2-sema-magic #x53593253)        ; "SY2S"
(defconstant sync2-waiter-bytes 128)

(define-guest-struct cell-sync2-mutex-attribute
  (sdk-version u32) (thread-types u16) (max-waiters u16) (recursive u8) (padding u8)
  (name u8 32) (reserved u8 86))

(define-guest-struct cell-sync2-cond-attribute
  (sdk-version u32) (max-waiters u16) (name u8 32) (reserved u8 90))

(define-guest-struct cell-sync2-semaphore-attribute
  (sdk-version u32) (thread-types u16) (max-waiters u16) (name u8 32) (reserved u8 88))

(define-guest-struct cell-sync2-queue-attribute
  (sdk-version u32) (thread-types u32) (element-size u32) (depth u32)
  (max-push-waiters u16) (max-pop-waiters u16) (name u8 32) (reserved u8 76))


;;; ---- attributes and buffer sizes ------------------------------------------------------

(defhle "cellSync2" "_cellSync2MutexAttributeInitialize" ((attr u32) (sdk-version u32))
  (when (= attr 0) (return-from hle cell_sync2_error_null_pointer))
  (guest-fill attr (guest-sizeof cell-sync2-mutex-attribute) 0)
  (guest-set cell-sync2-mutex-attribute sdk-version attr sdk-version)
  (guest-set cell-sync2-mutex-attribute thread-types attr sync2-all-thread-types)
  (guest-set cell-sync2-mutex-attribute max-waiters attr 15)
  (guest-write-literal (+ attr (guest-offset cell-sync2-mutex-attribute name)) "CellSync2Mutex")
  cell_ok)

(defhle "cellSync2" "_cellSync2CondAttributeInitialize" ((attr u32) (sdk-version u32))
  (when (= attr 0) (return-from hle cell_sync2_error_null_pointer))
  (guest-fill attr (guest-sizeof cell-sync2-cond-attribute) 0)
  (guest-set cell-sync2-cond-attribute sdk-version attr sdk-version)
  (guest-set cell-sync2-cond-attribute max-waiters attr 15)
  (guest-write-literal (+ attr (guest-offset cell-sync2-cond-attribute name)) "CellSync2Cond")
  cell_ok)

(defhle "cellSync2" "_cellSync2SemaphoreAttributeInitialize" ((attr u32) (sdk-version u32))
  (when (= attr 0) (return-from hle cell_sync2_error_null_pointer))
  (guest-fill attr (guest-sizeof cell-sync2-semaphore-attribute) 0)
  (guest-set cell-sync2-semaphore-attribute sdk-version attr sdk-version)
  (guest-set cell-sync2-semaphore-attribute thread-types attr sync2-all-thread-types)
  (guest-set cell-sync2-semaphore-attribute max-waiters attr 1)
  (guest-write-literal (+ attr (guest-offset cell-sync2-semaphore-attribute name)) "CellSync2Semaphore")
  cell_ok)

(defhle "cellSync2" "_cellSync2QueueAttributeInitialize" ((attr u32) (sdk-version u32))
  (when (= attr 0) (return-from hle cell_sync2_error_null_pointer))
  (guest-fill attr (guest-sizeof cell-sync2-queue-attribute) 0)
  (guest-set cell-sync2-queue-attribute sdk-version attr sdk-version)
  (guest-set cell-sync2-queue-attribute thread-types attr sync2-all-thread-types)
  (guest-set cell-sync2-queue-attribute element-size attr 16)
  (guest-set cell-sync2-queue-attribute depth attr 1024)
  (guest-set cell-sync2-queue-attribute max-push-waiters attr 15)
  (guest-set cell-sync2-queue-attribute max-pop-waiters attr 15)
  (guest-write-literal (+ attr (guest-offset cell-sync2-queue-attribute name)) "CellSync2Queue")
  cell_ok)

(defun sync2-estimate (waiters size)
  (declare (type (unsigned-byte 32) waiters size))
  (cond ((= size 0) cell_sync2_error_null_pointer)
        ((> waiters #x8000) cell_sync2_error_inval)
        (t (mem-write 32 size (* waiters sync2-waiter-bytes)) cell_ok)))

(defhle "cellSync2" "cellSync2MutexEstimateBufferSize" ((attr u32) (size u32))
  (if (= attr 0)
      cell_sync2_error_null_pointer
      (sync2-estimate (guest-ref cell-sync2-mutex-attribute max-waiters attr) size)))

(defhle "cellSync2" "cellSync2CondEstimateBufferSize" ((attr u32) (size u32))
  (if (= attr 0)
      cell_sync2_error_null_pointer
      (sync2-estimate (guest-ref cell-sync2-cond-attribute max-waiters attr) size)))

(defhle "cellSync2" "cellSync2SemaphoreEstimateBufferSize" ((attr u32) (size u32))
  (if (= attr 0)
      cell_sync2_error_null_pointer
      (sync2-estimate (guest-ref cell-sync2-semaphore-attribute max-waiters attr) size)))

(defhle "cellSync2" "cellSync2QueueEstimateBufferSize" ((attr u32) (size u32))
  (if (= attr 0)
      cell_sync2_error_null_pointer
      (sync2-estimate (+ (guest-ref cell-sync2-queue-attribute max-push-waiters attr)
                         (guest-ref cell-sync2-queue-attribute max-pop-waiters attr))
                      size)))

;;; ---- mutex ------------------------------------------------------------------------

(defhle "cellSync2" "cellSync2MutexInitialize" ((mutex u32) (buffer u32) (attr u32))
  (cond ((or (= mutex 0) (= attr 0)) cell_sync2_error_null_pointer)
        ((/= (logand mutex 127) 0) cell_sync2_error_align)
        ((and (> (guest-ref cell-sync2-mutex-attribute max-waiters attr) 0) (= buffer 0))
         cell_sync2_error_null_pointer)
        ((> (guest-ref cell-sync2-mutex-attribute max-waiters attr) #x8000) cell_sync2_error_inval)
        (t (guest-fill mutex 128 0)
           (mem-write 32 mutex sync2-mutex-magic)
           (mem-write 8 (+ mutex 8) (if (= (guest-ref cell-sync2-mutex-attribute recursive attr) 0) 0 1))
           cell_ok)))

(defun sync2-mutex-error (mutex)
  (declare (type (unsigned-byte 32) mutex))
  (cond ((= mutex 0) cell_sync2_error_null_pointer)
        ((/= (logand mutex 127) 0) cell_sync2_error_align)
        ((/= (mem-read 32 mutex) sync2-mutex-magic) cell_sync2_error_stat)
        (t cell_ok)))

(defhle "cellSync2" "cellSync2MutexFinalize" ((mutex u32))
  (let ((e (sync2-mutex-error mutex)))
    (cond ((/= e cell_ok) e)
          ((/= (mem-read 32 (+ mutex 4)) 0) cell_sync2_error_busy)
          (t (mem-write 32 mutex 0) cell_ok))))

;; The mutex (128 bytes, ours): the magic at 0, the lock count at 4, 1 at 8
;; when recursive, the owner's thread id at 12.

;; -> CELL_OK and the mutex taken; CELL_SYNC2_ERROR_BUSY when another thread
;; holds it; CELL_SYNC2_ERROR_DEADLK when this thread holds a mutex that is
;; not recursive
(defun sync2-mutex-take (mutex)
  (declare (type (unsigned-byte 32) mutex))
  (let ((n (mem-read 32 (+ mutex 4))) (me (ppu-thread-current-id)))
    (cond ((= n 0) (mem-write 32 (+ mutex 4) 1) (mem-write 32 (+ mutex 12) me) cell_ok)
          ((/= (mem-read 32 (+ mutex 12)) me) cell_sync2_error_busy)
          ((/= (mem-read 8 (+ mutex 8)) 0) (mem-write 32 (+ mutex 4) (wrap 32 (+ n 1))) cell_ok)
          (t cell_sync2_error_deadlk))))

(defhle "cellSync2" "cellSync2MutexLock" ((mutex u32) (config u32))
  (let ((e (sync2-mutex-error mutex)))
    (if (/= e cell_ok)
        e
        (let ((r (sync2-mutex-take mutex)))
          ;; held by another thread: try again when this one next runs
          ;; TODO: SPURS task/job waiters
          (if (= r cell_sync2_error_busy) (hle-retry cpu mutex) r)))))

(defhle "cellSync2" "cellSync2MutexTryLock" ((mutex u32) (config u32))
  (let ((e (sync2-mutex-error mutex)))
    (if (/= e cell_ok) e (sync2-mutex-take mutex))))

(defhle "cellSync2" "cellSync2MutexUnlock" ((mutex u32) (config u32))
  (let ((e (sync2-mutex-error mutex)) (n (mem-read 32 (+ mutex 4))))
    (cond ((/= e cell_ok) e)
          ((or (= n 0) (/= (mem-read 32 (+ mutex 12)) (ppu-thread-current-id))) cell_sync2_error_perm)
          (t (mem-write 32 (+ mutex 4) (- n 1))
             (when (= n 1)
               (mem-write 32 (+ mutex 12) 0)
               (hle-retry-wake mutex))
             cell_ok))))

;;; ---- semaphore ----------------------------------------------------------------------

(defhle "cellSync2" "cellSync2SemaphoreInitialize" ((sema u32) (buffer u32) (initial s32) (attr u32))
  (when (or (= sema 0) (= attr 0)) (return-from hle cell_sync2_error_null_pointer))
  (let ((waiters (guest-ref cell-sync2-semaphore-attribute max-waiters attr)))
    (cond ((and (>= waiters 2) (= buffer 0)) cell_sync2_error_null_pointer)
          ((/= (logand sema 127) 0) cell_sync2_error_align)
          ((or (> initial #x7FFFFF) (< initial -8388608) (= waiters 0) (and (= waiters 1) (/= buffer 0)))
           cell_sync2_error_inval)
          (t (guest-fill sema 128 0)
             (mem-write 32 sema sync2-sema-magic)
             (mem-write 32 (+ sema 4) (wrap 32 initial))
             cell_ok))))

(defun sync2-sema-error (sema count)
  (declare (type (unsigned-byte 32) sema count))
  (cond ((= sema 0) cell_sync2_error_null_pointer)
        ((/= (logand sema 127) 0) cell_sync2_error_align)
        ((> count #x7FFFFF) cell_sync2_error_inval)
        ((/= (mem-read 32 sema) sync2-sema-magic) cell_sync2_error_stat)
        (t cell_ok)))

(defun sync2-sema-count (sema)
  (declare (type (unsigned-byte 32) sema))
  (sext 32 (mem-read 32 (+ sema 4))))

(defhle "cellSync2" "cellSync2SemaphoreFinalize" ((sema u32))
  (let ((e (sync2-sema-error sema 0)))
    (if (/= e cell_ok) e (progn (mem-write 32 sema 0) cell_ok))))

(defhle "cellSync2" "cellSync2SemaphoreAcquire" ((sema u32) (count u32) (config u32))
  (let ((e (sync2-sema-error sema count)))
    (cond ((/= e cell_ok) e)
          ((>= (sync2-sema-count sema) count)
           (mem-write 32 (+ sema 4) (wrap 32 (- (sync2-sema-count sema) count)))
           cell_ok)
          (t (hle-retry cpu sema)))))

(defhle "cellSync2" "cellSync2SemaphoreTryAcquire" ((sema u32) (count u32) (config u32))
  (let ((e (sync2-sema-error sema count)))
    (cond ((/= e cell_ok) e)
          ((>= (sync2-sema-count sema) count)
           (mem-write 32 (+ sema 4) (wrap 32 (- (sync2-sema-count sema) count)))
           cell_ok)
          (t cell_sync2_error_busy))))

(defhle "cellSync2" "cellSync2SemaphoreRelease" ((sema u32) (count u32) (config u32))
  (let ((e (sync2-sema-error sema count)))
    (cond ((/= e cell_ok) e)
          ((> (+ (sync2-sema-count sema) count) #x7FFFFF) cell_sync2_error_inval)
          (t (mem-write 32 (+ sema 4) (wrap 32 (+ (sync2-sema-count sema) count)))
             (hle-retry-wake sema)
             cell_ok))))

(defhle "cellSync2" "cellSync2SemaphoreGetCount" ((sema u32) (count u32))
  (let ((e (sync2-sema-error sema 0)))
    (cond ((/= e cell_ok) e)
          ((= count 0) cell_sync2_error_null_pointer)
          (t (mem-write 32 count (wrap 32 (sync2-sema-count sema))) cell_ok))))

(defhle-todo "cellSync2"
  "cellSync2CondInitialize" "cellSync2CondFinalize" "cellSync2CondWait" "cellSync2CondSignal"
  "cellSync2CondSignalAll"
  "cellSync2QueueInitialize" "cellSync2QueueFinalize" "cellSync2QueuePush" "cellSync2QueueTryPush"
  "cellSync2QueuePop" "cellSync2QueueTryPop" "cellSync2QueueGetSize" "cellSync2QueueGetDepth")
