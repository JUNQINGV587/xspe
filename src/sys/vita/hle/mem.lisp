;;;; mem.lisp - the kernel's objects and memory: UIDs, names, memory blocks in user memory and CDRAM.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Objects. Every kernel object the game names (a thread, a semaphore, a
;;;; mutex, an event flag, a memory block...) is a UID: #x40010001 + 2 i for
;;;; row i of the object table [SCARLETNX src/vita/runtime/process.c,
;;;; UID_BASE], with its kind, its name (31 bytes kept in the kernel's data)
;;;; and four words whose meaning is the kind's.
;;;;
;;;; Memory. sceKernelAllocMemBlock takes a type: user main memory
;;;; (SCE_KERNEL_MEMBLOCK_TYPE_USER_RW #x0C20D060, its uncached form
;;;; #x0C208060), physically contiguous main memory (#x0C80D060, #x0D808060:
;;;; 1 MiB granules) or CDRAM (#x09408060: 256 KiB granules) [VITAHEADERS
;;;; psp2/kernel/sysmem.h]. A block is the first fit in its region
;;;; (params.lisp: user memory, CDRAM) at its granule, as ScarletNX's vita_alloc
;;;; does; the threads' stacks are blocks of user memory too. Fresh memory is
;;;; zero: a block below the region's high-water mark (memory given back
;;;; before) is zeroed, one above it is untouched host memory.

(in-package :sys.vita)

(defconstant +max-objects+ 1024)
(defconstant +uid-base+ #x40010001)
(defconstant +kname-base+ (+ +kdata-base+ #x80000))   ; 32 bytes an object's name

;; object kinds
(defconstant +obj-free+ 0)
(defconstant +obj-thread+ 1)
(defconstant +obj-sema+ 2)
(defconstant +obj-mutex+ 3)
(defconstant +obj-lwmutex+ 4)
(defconstant +obj-evf+ 5)
(defconstant +obj-cond+ 6)
(defconstant +obj-lwcond+ 7)
(defconstant +obj-memblock+ 8)
(defconstant +obj-callback+ 9)
(defconstant +obj-module+ 10)
(defconstant +obj-rwlock+ 11)

;; the kernel's error codes [VITAHEADERS psp2/kernel/error.h]
(defconstant +kerr-error+ #x80020001)
(defconstant +kerr-invalid-argument+ #x80020005)
(defconstant +kerr-illegal-type+ #x8002000C)
(defconstant +kerr-no-memory+ #x8002710B)
(defconstant +kerr-unknown-uid+ #x80028001)
(defconstant +kerr-unknown-thread+ #x80028021)
(defconstant +kerr-wait-timeout+ #x80028005)
(defconstant +kerr-wait-cancel+ #x80028007)
(defconstant +kerr-not-dormant+ #x80028028)
(defconstant +kerr-sema-zero+ #x80028102)
(defconstant +kerr-sema-ovf+ #x80028103)
(defconstant +kerr-mutex-recursive+ #x80028142)
(defconstant +kerr-mutex-unlocked+ #x80028144)
(defconstant +kerr-mutex-not-owned+ #x80028146)
(defconstant +kerr-lwmutex-unlocked+ #x80028184)
(defconstant +kerr-lwmutex-not-owned+ #x80028186)
(defconstant +kerr-evf-cond+ #x800280E3)

(declaim (type (simple-array u8 (1024)) *obj-kind*)
         (type (simple-array u32 (1024)) *obj-a* *obj-b* *obj-c* *obj-d*))
(defparameter *obj-kind* (make-array 1024 :element-type 'u8 :initial-element 0))
(defparameter *obj-a* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *obj-b* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *obj-c* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *obj-d* (make-array 1024 :element-type 'u32 :initial-element 0))

(defun obj-name (i) (declare (type u32 i)) (+ +kname-base+ (* 32 i)))
(defun obj-uid (i) (declare (type u32 i)) (+ +uid-base+ (* 2 i)))

(defun obj-new (kind name)
  "a new object of KIND named by the guest string at NAME (0: none) -> its row, or 1024 when the
   table is full"
  (declare (type u32 kind name))
  (let ((r +max-objects+))
    (declare (type u32 r))
    (dotimes (i +max-objects+)
      (when (and (= r +max-objects+) (= (aref *obj-kind* i) +obj-free+)) (setq r i)))
    (when (< r +max-objects+)
      (setf (aref *obj-kind* r) kind (aref *obj-a* r) 0 (aref *obj-b* r) 0 (aref *obj-c* r) 0 (aref *obj-d* r) 0)
      (let ((n (if (= name 0) 0 (cstr-len name 31))))
        (guest-zero (obj-name r) 32)
        (unless (= n 0) (guest-move (obj-name r) name n))))
    r))

(defun obj-of (uid kind)
  "the row of the object UID of KIND, or 1024"
  (declare (type u32 uid kind))
  (let ((i (ash (- uid +uid-base+) -1)))
    (if (and (>= uid +uid-base+) (= (logand (- uid +uid-base+) 1) 0) (< i +max-objects+)
             (= (aref *obj-kind* i) kind))
        i
        +max-objects+)))

(defun obj-delete (i) (declare (type u32 i)) (when (< i +max-objects+) (setf (aref *obj-kind* i) +obj-free+)) nil)

;;; ---- memory -------------------------------------------------------------------------------------

(defconstant +max-allocs+ 1024)
(declaim (type (simple-array u32 (1024)) *al-addr* *al-size*)
         (type u32 *user-high* *cdram-high* *user-used* *cdram-used*))
(defparameter *al-addr* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *al-size* (make-array 1024 :element-type 'u32 :initial-element 0))   ; 0: a free row
(defparameter *user-high* +user-base+)     ; above it, user memory was never given out
(defparameter *cdram-high* +cdram-base+)
(defparameter *user-used* 0)
(defparameter *cdram-used* 0)
;; the main thread's stack is the top of user memory (cpu.lisp): blocks stay below it
(defconstant +user-alloc-end+ (- +user-end+ +main-stack-max+))

(defun user-base ()
  "where user memory starts: +USER-BASE+, or past the image on the next MiB when the eboot's segments
   reach that far (params.lisp)"
  (let ((top (image-top)))
    (declare (type u64 top))
    (if (<= top +user-base+) +user-base+ (wrap 32 (logand (+ top #xFFFFF) #xFFF00000)))))

(defun mem-alloc (cdram size align)
  "SIZE bytes (rounded up to ALIGN, at least a page) of CDRAM (CDRAM 1) or user memory, aligned,
   zero -> the address, 0 when there is no room"
  (declare (type u32 cdram size align))
  (let* ((align (max align #x1000)) (size (* align (ceiling (max size 1) align)))
         (base (if (= cdram 1) +cdram-base+ (user-base))) (end (if (= cdram 1) +cdram-end+ +user-alloc-end+))
         (slot +max-allocs+) (at base) (moved 1))
    (declare (type u32 slot) (type u64 align size base end at moved))
    (dotimes (i +max-allocs+) (when (and (= slot +max-allocs+) (= (aref *al-size* i) 0)) (setq slot i)))
    (loop while (and (= moved 1) (<= (+ at size) end)) do
      (setq moved 0)
      (dotimes (i +max-allocs+)
        (let ((a (aref *al-addr* i)) (s (aref *al-size* i)))
          (when (and (/= s 0) (< at (+ a s)) (< a (+ at size)))
            (setq at (* align (ceiling (+ a s) align)) moved 1)))))
    (if (or (= slot +max-allocs+) (> (+ at size) end))
        0
        (let ((high (if (= cdram 1) *cdram-high* *user-high*)))
          (setf (aref *al-addr* slot) (wrap 32 at) (aref *al-size* slot) (wrap 32 size))
          ;; memory given back before is zeroed; memory above the high-water mark was never written
          (when (< at high) (guest-zero (wrap 32 at) (- (min (+ at size) high) at)))
          (if (= cdram 1)
              (setq *cdram-high* (wrap 32 (max high (+ at size))) *cdram-used* (wrap 32 (+ *cdram-used* size)))
              (setq *user-high* (wrap 32 (max high (+ at size))) *user-used* (wrap 32 (+ *user-used* size))))
          (wrap 32 at)))))

(defun mem-free (addr)
  "give back the memory at ADDR"
  (declare (type u32 addr))
  (dotimes (i +max-allocs+)
    (when (and (/= (aref *al-size* i) 0) (= (aref *al-addr* i) addr))
      (if (>= addr +cdram-base+)
          (setq *cdram-used* (- *cdram-used* (aref *al-size* i)))
          (setq *user-used* (- *user-used* (aref *al-size* i))))
      (setf (aref *al-size* i) 0)))
  nil)

;;; ---- memory blocks (SceSysmem) --------------------------------------------------------------------
;;; A block's object: a its address, b its size, c its type

(defun memblock-alloc (name type size)
  "a memory block of TYPE -> its UID, or an error"
  (declare (type u32 name type size))
  (let* ((cdram (if (= type #x09408060) 1 0))
         (align (cond ((= cdram 1) #x40000) ((or (= type #x0C80D060) (= type #x0D808060)) #x100000) (t #x1000)))
         (known (or (= cdram 1) (= type #x0C20D060) (= type #x0C208060) (= type #x0C80D060) (= type #x0D808060))))
    (if (not known)
        (progn (say 1 "kernel: memory block type " (hex type 8) " unknown") +kerr-illegal-type+)
        (let ((a (mem-alloc cdram size align)))
          (if (= a 0)
              +kerr-no-memory+
              (let ((o (obj-new +obj-memblock+ name)))
                (if (= o +max-objects+)
                    (progn (mem-free a) +kerr-no-memory+)
                    (progn
                      (setf (aref *obj-a* o) a (aref *obj-b* o) (* align (ceiling (max size 1) align))
                            (aref *obj-c* o) type)
                      (say 2 "kernel: memory block " (hex (obj-uid o) 8) " at " (hex a 8) " size " (hex size 1)
                           " type " (hex type 8))
                      (obj-uid o)))))))))

(defvhle "sceKernelAllocMemBlock" (name type size)
  (memblock-alloc name type size))

(defvhle "sceKernelFreeMemBlock" (uid)
  (let ((o (obj-of uid +obj-memblock+)))
    (if (= o +max-objects+)
        +kerr-unknown-uid+
        (progn (mem-free (aref *obj-a* o)) (obj-delete o) 0))))

(defvhle "sceKernelGetMemBlockBase" (uid out)
  (let ((o (obj-of uid +obj-memblock+)))
    (if (= o +max-objects+)
        +kerr-unknown-uid+
        (progn (mem-write 32 out (aref *obj-a* o) :le) 0))))

(defun memblock-at (addr)
  "the UID of the memory block holding ADDR, or 0"
  (declare (type u32 addr))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (o +max-objects+)
      (when (and (= r 0) (= (aref *obj-kind* o) +obj-memblock+) (>= addr (aref *obj-a* o))
                 (< (- addr (aref *obj-a* o)) (aref *obj-b* o)))
        (setq r (obj-uid o))))
    r))

(defvhle "sceKernelFindMemBlockByAddr" (addr)
  (let ((u (memblock-at addr))) (if (= u 0) +kerr-unknown-uid+ u)))

;; SceKernelFreeMemorySizeInfo: size, size_user, size_cdram, size_phycont
(defvhle "sceKernelGetFreeMemorySize" (info)
  (let ((user (- (- +user-alloc-end+ (user-base)) *user-used*)) (cdram (- (- +cdram-end+ +cdram-base+) *cdram-used*)))
    (mem-write 32 (+ info 4) user :le)
    (mem-write 32 (+ info 8) cdram :le)
    (mem-write 32 (+ info 12) #x1000000 :le)
    0))
