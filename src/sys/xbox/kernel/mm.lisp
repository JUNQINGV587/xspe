;;;; mm.lisp - the kernel's memory calls: contiguous and system memory, virtual memory, the pool.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The machine has no paging (sys/xbox/params.lisp): every allocation is a
;;;; run of RAM's pages (sys/xbox/mem.lisp). Virtual memory
;;;; (NtAllocateVirtualMemory) is given at the pages' own addresses, from
;;;; the lowest free; contiguous memory (MmAllocateContiguousMemory*) and
;;;; system memory at their 80000000h addresses, from the highest free, as
;;;; the console's kernel gives contiguous memory from the top *(unverified)*.
;;;; A reservation is committed memory here: its pages are RAM's from the
;;;; start. The protection is recorded and read back, not enforced (no
;;;; page tables).
;;;;
;;;; The pool (ExAllocatePoolWithTag) is a run of 1 MiB of RAM taken at
;;;; boot, given in 16-byte granules after a header of 16 bytes that holds
;;;; the block's size *(unverified: the console's pool header)*.

(in-package :sys.xbox.kernel)

(defconstant +mem-commit+ #x1000)
(defconstant +mem-reserve+ #x2000)
(defconstant +mem-decommit+ #x4000)
(defconstant +mem-release+ #x8000)
(defconstant +mem-free+ #x10000)
(defconstant +mem-private+ #x20000)
(defconstant +mem-image+ #x1000000)
(defconstant +mem-top-down+ #x100000)
(defconstant +page-readwrite+ 4)

(defconstant +pool-size+ #x100000)
(defconstant +pool-granules+ (floor +pool-size+ 16))

(declaim (type (simple-array u32 (4096)) *al-protect*)
         (type (simple-array u8 (65536)) *pool-used*)
         (type u32 *pool-base* *pool-blocks*))
(defparameter *al-protect* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *pool-used* (make-array 65536 :element-type 'u8 :initial-element 0))
(defparameter *pool-base* 0)
(defparameter *pool-blocks* 0)

(defun pages-of (bytes) (declare (type u32 bytes)) (ceiling (max bytes 1) +page+))

(defun mm-alloc (bytes low high align top-down kind protect)
  "an allocation of BYTES within [LOW, HIGH], aligned to ALIGN bytes -> its first page, or +NO-PAGE+"
  (declare (type u32 bytes low high align top-down protect) (type u8 kind))
  (let* ((n (pages-of bytes)) (p (phys-alloc n low high (max 1 (floor align +page+)) top-down)))
    (declare (type u32 n p))
    (if (= p +no-page+)
        +no-page+
        (let ((s (al-add p n kind)))
          (declare (type (signed-byte 32) s))
          (if (< s 0)
              +no-page+
              (progn (setf (aref *al-protect* s) protect)
                     (mem-zero (* p +page+) (* n +page+))
                     p))))))

;;; ---- contiguous and system memory ------------------------------------------------------------------

(defkernel "MmAllocateContiguousMemory" (bytes)
  (let ((p (mm-alloc bytes 0 #xFFFFFFFF 0 1 +al-contig+ +page-readwrite+)))
    (if (= p +no-page+) 0 (+ +ram-mirror+ (* p +page+)))))

;; MmAllocateContiguousMemoryEx(NumberOfBytes, LowestAcceptableAddress, HighestAcceptableAddress,
;; Alignment, ProtectionType)
(defkernel "MmAllocateContiguousMemoryEx" (bytes low high align protect)
  (let ((p (mm-alloc bytes low high align 1 +al-contig+ protect)))
    (if (= p +no-page+) 0 (+ +ram-mirror+ (* p +page+)))))

(defun mm-free-at (a)
  "the allocation that starts at A freed -> its bytes, or 0 when none starts there"
  (declare (type u32 a))
  (let ((s (al-find a)))
    (declare (type (signed-byte 32) s))
    (if (or (< s 0) (/= (* (aref *al-first* s) +page+) (phys-of a)))
        0
        (let ((n (* (aref *al-pages* s) +page+))) (al-free s) n))))

(defkernel "MmFreeContiguousMemory" (base) (mm-free-at base) 0)

;; MmAllocateSystemMemory(NumberOfBytes, Protect): at its 80000000h address
(defkernel "MmAllocateSystemMemory" (bytes protect)
  (let ((p (mm-alloc bytes 0 #xFFFFFFFF 0 1 +al-system+ protect)))
    (if (= p +no-page+) 0 (+ +ram-mirror+ (* p +page+)))))

;; MmFreeSystemMemory(BaseAddress, NumberOfBytes) -> the pages freed
(defkernel "MmFreeSystemMemory" (base bytes) (floor (mm-free-at base) +page+))

;; MmClaimGpuInstanceMemory(NumberOfBytes, NumberOfPaddingBytes*): the end of the GPU's instance memory, RAM's
;; top (params.lisp); the padding 0 *(unverified)*
(defkernel "MmClaimGpuInstanceMemory" (bytes padding-out)
  (unless (= padding-out 0) (wr32 padding-out 0))
  (+ +ram-mirror+ +ram-size+))

(defkernel "MmGetPhysicalAddress" (a) (phys-of a))

;; no paging: pages never move or leave RAM, so locking, unlocking and keeping them across a reboot do nothing
(defkernel "MmLockUnlockBufferPages" (base bytes unlock) 0)
(defkernel "MmLockUnlockPhysicalPage" (phys unlock) 0)
(defkernel "MmPersistContiguousMemory" (base bytes persist) 0)

(defkernel "MmQueryAddressProtect" (a)
  (let ((s (al-find a)))
    (declare (type (signed-byte 32) s))
    (if (< s 0) 0 (aref *al-protect* s))))

(defkernel "MmSetAddressProtect" (base bytes protect)
  (let ((s (al-find base)))
    (declare (type (signed-byte 32) s))
    (unless (< s 0) (setf (aref *al-protect* s) protect))
    0))

(defkernel "MmQueryAllocationSize" (a)
  (let ((s (al-find a)))
    (declare (type (signed-byte 32) s))
    (if (< s 0) 0 (* (aref *al-pages* s) +page+))))

;; MmQueryStatistics(MM_STATISTICS*) [NXDK]: Length must be 36
(defkernel "MmQueryStatistics" (st)
  (if (/= (rd32 st) 36)
      +status-invalid-parameter+
      (let ((virt 0) (image 0) (other 0))
        (declare (type u32 virt image other))
        (dotimes (i +allocs+)
          (case (aref *al-kind* i)
            (2 (setq virt (+ virt (aref *al-pages* i))))
            (1 (setq image (+ image (aref *al-pages* i))))
            (0 nil)
            (otherwise (setq other (+ other (aref *al-pages* i))))))
        (wr32 (+ st 4) +ram-pages+)
        (wr32 (+ st 8) (- +ram-pages+ *pages-used*))
        (wr32 (+ st 12) (* virt +page+))
        (wr32 (+ st 16) (* virt +page+))
        (wr32 (+ st 20) 0)
        (wr32 (+ st 24) other)
        (wr32 (+ st 28) 0)
        (wr32 (+ st 32) image)
        +ok+)))

;;; ---- virtual memory ----------------------------------------------------------------------------------

;; NtAllocateVirtualMemory(BaseAddress*, ZeroBits, RegionSize*, AllocationType, Protect): at *BaseAddress
;; when it is not 0 (a commit inside an allocation is done already), else at the lowest free pages
(defkernel "NtAllocateVirtualMemory" (base-p zero-bits size-p type protect)
  (let* ((want (rd32 base-p)) (size (rd32 size-p)))
    (declare (type u32 want size))
    (cond ((= size 0) +status-invalid-parameter+)
          ((/= want 0)
           (let ((s (al-find want)) (first (floor want +page+)))
             (declare (type (signed-byte 32) s) (type u32 first))
             (cond ((>= s 0)
                    ;; inside an allocation: a commit of reserved (here: committed) pages
                    (if (<= (+ want size) (* (+ (aref *al-first* s) (aref *al-pages* s)) +page+))
                        (progn (wr32 base-p (* first +page+))
                               (wr32 size-p (* (pages-of (+ (- want (* first +page+)) size)) +page+))
                               +ok+)
                        +status-conflicting-addresses+))
                   ((and (< want +kernel-phys+) (pages-free-p first (pages-of (+ (- want (* first +page+)) size))))
                    (let* ((n (pages-of (+ (- want (* first +page+)) size))) (sl (al-add first n +al-virtual+)))
                      (declare (type u32 n) (type (signed-byte 32) sl))
                      (if (< sl 0)
                          +status-no-memory+
                          (progn (setf (aref *al-protect* sl) protect)
                                 (mem-zero (* first +page+) (* n +page+))
                                 (wr32 base-p (* first +page+)) (wr32 size-p (* n +page+))
                                 +ok+))))
                   (t +status-conflicting-addresses+))))
          (t
           (let ((p (mm-alloc size #x10000 #xFFFFFFFF 16 (if (logtest type +mem-top-down+) 1 0) +al-virtual+ protect)))
             (if (= p +no-page+)
                 +status-no-memory+
                 (progn (wr32 base-p (* p +page+)) (wr32 size-p (* (pages-of size) +page+)) +ok+)))))))

;; NtFreeVirtualMemory(BaseAddress*, FreeSize*, FreeType): MEM_RELEASE frees the allocation at its base;
;; MEM_DECOMMIT keeps the pages (a reservation is committed memory here)
(defkernel "NtFreeVirtualMemory" (base-p size-p type)
  (let ((a (rd32 base-p)))
    (if (logtest type +mem-release+)
        (let ((n (mm-free-at a)))
          (if (= n 0)
              +status-memory-not-allocated+
              (progn (wr32 size-p n) +ok+)))
        (if (< (al-find a) 0) +status-memory-not-allocated+ +ok+))))

;; NtQueryVirtualMemory(BaseAddress, MEMORY_BASIC_INFORMATION*): BaseAddress, AllocationBase,
;; AllocationProtect, RegionSize, State, Protect, Type (28 bytes) *(unverified layout: Windows')*
(defkernel "NtQueryVirtualMemory" (a info)
  (let ((s (al-find a)) (page (* (floor (phys-of a) +page+) +page+)))
    (declare (type (signed-byte 32) s) (type u32 page))
    (if (>= s 0)
        (let ((base (* (aref *al-first* s) +page+)) (view (logand a +ram-mirror+)))
          (declare (type u32 base view))
          (wr32 info (+ view page)) (wr32 (+ info 4) (+ view base)) (wr32 (+ info 8) (aref *al-protect* s))
          (wr32 (+ info 12) (- (+ base (* (aref *al-pages* s) +page+)) page))
          (wr32 (+ info 16) +mem-commit+) (wr32 (+ info 20) (aref *al-protect* s))
          (wr32 (+ info 24) (if (= (aref *al-kind* s) +al-image+) +mem-image+ +mem-private+))
          +ok+)
        (let ((p (floor page +page+)) (n 0))
          (declare (type u32 p n))
          (if (>= p +ram-pages+)
              +status-invalid-parameter+
              (progn
                (loop while (and (< (+ p n) +ram-pages+) (= (aref *page-used* (+ p n)) 0)) do (setq n (+ n 1)))
                (wr32 info (logand a #xFFFFF000)) (wr32 (+ info 4) 0) (wr32 (+ info 8) 0)
                (wr32 (+ info 12) (* (max n 1) +page+)) (wr32 (+ info 16) +mem-free+) (wr32 (+ info 20) 1)
                (wr32 (+ info 24) 0)
                +ok+))))))

;;; ---- the pool ----------------------------------------------------------------------------------------

(defun pool-init ()
  (let ((p (phys-alloc (floor +pool-size+ +page+) 0 #xFFFFFFFF 1 1)))
    (declare (type u32 p))
    (setq *pool-base* 0 *pool-blocks* 0)
    (dotimes (i +pool-granules+) (setf (aref *pool-used* i) 0))
    (unless (or (= p +no-page+) (< (al-add p (floor +pool-size+ +page+) +al-system+) 0))
      (setq *pool-base* (+ +ram-mirror+ (* p +page+)))))
  nil)

;; ExAllocatePoolWithTag(NumberOfBytes, Tag) -> the block, or 0
(defkernel "ExAllocatePoolWithTag" (bytes tag)
  (let ((need (+ 1 (ceiling bytes 16))) (run 0) (at 0))
    (declare (type u32 need run at))
    (if (or (= *pool-base* 0) (> need +pool-granules+))
        0
        (progn
          (dotimes (i +pool-granules+)
            (if (= (aref *pool-used* i) 0)
                (progn (when (= run 0) (setq at i)) (setq run (+ run 1)))
                (setq run 0))
            (when (= run need) (return)))
          (if (< run need)
              0
              (let ((a (+ *pool-base* (* 16 at))))
                (dotimes (k need) (setf (aref *pool-used* (+ at k)) 1))
                (mem-zero a (* 16 need))
                (wr32 a bytes) (wr32 (+ a 4) tag)
                (setq *pool-blocks* (+ *pool-blocks* 1))
                (+ a 16)))))))

(defun pool-block-p (a)
  (declare (type u32 a))
  (and (/= *pool-base* 0) (>= a (+ *pool-base* 16)) (< a (+ *pool-base* +pool-size+)) (= (mod (- a *pool-base*) 16) 0)))

(defkernel "ExFreePool" (a)
  (when (pool-block-p a)
    (let ((g (- (floor (- a *pool-base*) 16) 1)) (need (+ 1 (ceiling (rd32 (- a 16)) 16))))
      (declare (type u32 g need))
      (dotimes (k need) (when (< (+ g k) +pool-granules+) (setf (aref *pool-used* (+ g k)) 0)))
      (setq *pool-blocks* (- *pool-blocks* 1))))
  0)

(defkernel "ExQueryPoolBlockSize" (a)
  (if (pool-block-p a) (rd32 (- a 16)) 0))
