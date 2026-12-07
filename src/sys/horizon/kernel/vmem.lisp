;;;; vmem.lisp - the process's memory map, and the SVCs of the heap, permissions, attributes and QueryMemory.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2026 the ScarletNX contributors
;;;; Ported from ScarletNX's src/nx/hle/svc/svc_mem.c (check_range,
;;;; range_ok, svc_set_heap_size, svc_set_mem_perm, svc_set_mem_attr,
;;;; svc_query, used_memory), src/nx/memory/mem.c (mem_query, mem_heap_set) and
;;;; src/nx/runtime/loader.c (protect) ([SCARLETNX]). svc_mem.c ports
;;;; Eden's svc_memory.cpp, svc_query_memory.cpp, k_page_table_base.cpp and
;;;; k_memory_block.h ([EDEN]):
;;;;   SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
;;;;   SPDX-FileCopyrightText: Copyright 2023 yuzu Emulator Project
;;;;   SPDX-FileCopyrightText: Copyright 2020 yuzu Emulator Project
;;;;
;;;; The map. The 39-bit space is a list of blocks, sorted by address, with
;;;; no gap: each has a state (Switchbrew "SVC", MemoryState: the type in
;;;; the low byte, the kernel's flags above it, as k_memory_block.h has
;;;; them), a permission (MemoryPermission) and an attribute
;;;; (MemoryAttribute). A block ends where the next starts, the last at the
;;;; end of the space; from there up QueryMemory says one block that is
;;;; inaccessible, as the console does. Equal neighbours merge. The table
;;;; has VM-MAX (256) blocks, a limit of xspe, not of the console: a change
;;;; that would need more answers OutOfResource, as the console does when
;;;; its block slab is empty, and the log says the limit and the change
;;;; (the first time in a run).
;;;;
;;;; The map is the kernel's record only. The wide space has no
;;;; permissions: every byte reads and writes, whatever its block says.
;;;; A fault on a page that the program may not touch is not modelled.
;;;;
;;;; At the boot (vm-boot), as ScarletNX's loader and kernel map them:
;;;;   * each module: its text Code RX, its read-only data Code R, its data
;;;;     and BSS CodeData RW (protect: a page that two segments share takes
;;;;     the text's permission, or the data's);
;;;;   * the main thread's stack: the NPDM's size below the stack pointer,
;;;;     Stack RW;
;;;;   * the threads' TLS blocks at +TLS-BASE+: ThreadLocal RW.
;;;;
;;;; The account (GetInfo 7 and 22, info.lisp; SetHeapSize's limit): the
;;;; modules, the main thread's stack, the heap and the NPDM's system
;;;; resource, each once (used_memory).
;;;;
;;;; The SVCs (Switchbrew "SVC"; the checks and their order ScarletNX's):
;;;;
;;;;   * SetHeapSize (0x01): a size off the 2 MiB step, or of +HEAP-SIZE-MAX+
;;;;     or more, InvalidSize; more than the heap region leaves beside the
;;;;     modules and the main stack, OutOfMemory; more than the account
;;;;     leaves of the total memory, LimitReached. A heap that grows needs
;;;;     its new pages free, and maps them Normal RW. A heap that shrinks
;;;;     needs each page that goes Normal RW with no attribute, and frees
;;;;     it; the pages read as zero after it (HOST-WMEM-ZERO). Then the
;;;;     heap region's base.
;;;;   * SetMemoryPermission (0x02): the range's checks (check_range), a
;;;;     permission other than none, R or RW, InvalidNewMemoryPermission;
;;;;     a range out of the space, or a block in it whose state may not be
;;;;     reprotected or has an attribute, InvalidCurrentMemory.
;;;;   * SetMemoryAttribute (0x03): the range's checks; a MASK that does
;;;;     not hold ATTR, or names more than Uncached and PermissionLocked,
;;;;     InvalidCombination; a range out of the space, or a block in it whose
;;;;     state may not change its attribute or that has an attribute other
;;;;     than those two (and GpuSharable), InvalidCurrentMemory. The
;;;;     attributes of MASK then become ATTR's. A block that is
;;;;     PermissionLocked refuses SetMemoryPermission.
;;;;   * QueryMemory (0x06): the block at the address as the console's
;;;;     MemoryInfo (base, size, the state's type, the attribute, the
;;;;     permission, the IPC and device references, 0x28 bytes) at
;;;;     OUT-MEMORY-INFO, which must be mapped and writable
;;;;     (InvalidPointer). The page info is 0.
;;;;
;;;;   * MapMemory (0x04): a view of SRC at DST. Addresses off a page,
;;;;     InvalidAddress; a size of 0 or not of whole pages, InvalidSize; a
;;;;     range that wraps or SRC out of the space, InvalidCurrentMemory; DST
;;;;     in neither the stack region (the view is Stack) nor the alias region
;;;;     (the view is Normal), InvalidMemoryRegion; DST not free, or SRC
;;;;     not of a state that can alias, RW, with no attribute,
;;;;     InvalidCurrentMemory. Then SRC has no permission and is Locked.
;;;;     The view is a copy of SRC's bytes, in hle and in mle, as ScarletNX
;;;;     makes it without its alias pool: the program cannot touch SRC
;;;;     meanwhile.
;;;;   * UnmapMemory (0x05): the same checks; SRC not Locked with no
;;;;     permission, or DST not a view of that state, InvalidCurrentMemory.
;;;;     The view's bytes go back to SRC, DST is free and reads as zero, and
;;;;     SRC is RW with no attribute again.
;;;;   * CreateTransferMemory (0x15): the range's checks; a permission other
;;;;     than none, R or RW, InvalidNewMemoryPermission; a range out of the
;;;;     space, or a block in it not of a state that can transfer, RW, with
;;;;     no attribute, InvalidCurrentMemory; no free slot (TMEM-MAX),
;;;;     OutOfResource; no free handle, OutOfHandles. The range takes the
;;;;     permission and is Locked while the object lives, and its last
;;;;     handle's close makes it RW with no attribute again (tmem_destroy).
;;;;
;;;; A shared memory that the program maps is Shared memory with its
;;;; permission until the unmap (shmem.lisp).
;;;;
;;;; Not done yet: the physical memory SVCs, MapTransferMemory, code
;;;; memory, the IPC and device references, the region
;;;; checks of shared memory, and xspe's own blocks in the space (the nn
;;;; hooks', the shared memories' backing), which the map says are free.

(in-package :sys.horizon.kernel)

;;; ---- states, permissions and attributes ----------------------------------------------------

(defconstant ms-free 0)
(defconstant ms-code #x04DC7E03)
(defconstant ms-code-data #x07FEBD04)
(defconstant ms-normal #x077EBD05)
(defconstant ms-shared #x04402006)
(defconstant ms-stack #x045C3C0B)
(defconstant ms-tls #x0400000C)
(defconstant ms-inaccessible #x10)
(defconstant msf-can-reprotect #x100)          ; the state's flags (k_memory_block.h)
(defconstant msf-can-alias #x8000)
(defconstant msf-can-transfer #x20000)
(defconstant msf-can-change-attr #x1000000)
(defconstant perm-none 0)
(defconstant perm-r 1)
(defconstant perm-w 2)
(defconstant perm-rw 3)
(defconstant perm-rx 5)
(defconstant perm-any #xFF)                    ; vm-range-ok: any permission
(defconstant ma-locked 1)
(defconstant ma-set-mask #x18)                ; Uncached and PermissionLocked: what SetMemoryAttribute sets
(defconstant ma-gpu-sharable #x20)
(defconstant ma-all #xFF)

(defconstant rc-out-of-memory #xD001)          ; 104
(defconstant rc-invalid-memory-region #xDC01)  ; 110
(defconstant rc-limit-reached #x10801)         ; 132

(defconstant +as-end+ (ash 1 +aspace-bits+))
(defconstant +page-mask+ #xFFF)

;;; ---- the map -----------------------------------------------------------------------------------

(defconstant vm-max 256)
;; what vm-change changes: the state, the permission, the attributes of a mask
(defconstant vm-set-state 1)
(defconstant vm-set-perm 2)
(defconstant vm-set-attr 4)

(declaim (type (simple-array (unsigned-byte 64) (256)) *vm-addr*)
         (type (simple-array (unsigned-byte 32) (256)) *vm-state*)
         (type (simple-array (unsigned-byte 8) (256)) *vm-perm* *vm-attr*)
         (type (unsigned-byte 32) *vm-count* *vm-said-full*)
         (type (unsigned-byte 64) *vm-code* *vm-stack* *vm-heap*))
(defparameter *vm-addr* (make-array 256 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *vm-state* (make-array 256 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *vm-perm* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *vm-attr* (make-array 256 :element-type '(unsigned-byte 8) :initial-element 0))
(defparameter *vm-count* 1)
(defparameter *vm-said-full* 0)  ; 1 once the log says that the table is full
(defparameter *vm-code* 0)       ; the account: the modules' bytes
(defparameter *vm-stack* 0)      ; the main thread's stack
(defparameter *vm-heap* 0)       ; the heap's size (SetHeapSize)

(defun vm-reset ()
  "the whole space one free block, the account empty"
  (setf (aref *vm-addr* 0) 0 (aref *vm-state* 0) ms-free (aref *vm-perm* 0) perm-none (aref *vm-attr* 0) 0)
  (setq *vm-count* 1 *vm-code* 0 *vm-stack* 0 *vm-heap* 0 *vm-said-full* 0)
  nil)

(defun vm-end (i)
  "where block I ends"
  (declare (type (unsigned-byte 32) i))
  (if (< (+ i 1) *vm-count*) (aref *vm-addr* (+ i 1)) +as-end+))

(defun vm-index (a)
  "the block that holds A, an address of the space"
  (declare (type (unsigned-byte 64) a))
  (let ((i 0))
    (declare (type (unsigned-byte 32) i))
    (loop while (and (< (+ i 1) *vm-count*) (<= (aref *vm-addr* (+ i 1)) a)) do (setq i (+ i 1)))
    i))

(defun vm-in-space (a size)
  (declare (type (unsigned-byte 64) a size))
  (and (< a +as-end+) (<= size (- +as-end+ a))))

(defun vm-split (a)
  "a block starts at A, an address of the space; the table has room for one more"
  (declare (type (unsigned-byte 64) a))
  (let ((i (vm-index a)))
    (declare (type (unsigned-byte 32) i))
    (when (/= (aref *vm-addr* i) a)
      (loop for j from *vm-count* downto (+ i 2) do
        (setf (aref *vm-addr* j) (aref *vm-addr* (- j 1)) (aref *vm-state* j) (aref *vm-state* (- j 1))
              (aref *vm-perm* j) (aref *vm-perm* (- j 1)) (aref *vm-attr* j) (aref *vm-attr* (- j 1))))
      (setf (aref *vm-addr* (+ i 1)) a (aref *vm-state* (+ i 1)) (aref *vm-state* i)
            (aref *vm-perm* (+ i 1)) (aref *vm-perm* i) (aref *vm-attr* (+ i 1)) (aref *vm-attr* i))
      (setq *vm-count* (+ *vm-count* 1)))
    nil))

(defun vm-merge ()
  "each block that equals the one before it joins it"
  (let ((k 0))
    (declare (type (unsigned-byte 32) k))
    (dotimes (i *vm-count*)
      (unless (and (> i 0) (= (aref *vm-state* i) (aref *vm-state* k)) (= (aref *vm-perm* i) (aref *vm-perm* k))
                   (= (aref *vm-attr* i) (aref *vm-attr* k)))
        (when (> i 0) (setq k (+ k 1)))
        (setf (aref *vm-addr* k) (aref *vm-addr* i) (aref *vm-state* k) (aref *vm-state* i)
              (aref *vm-perm* k) (aref *vm-perm* i) (aref *vm-attr* k) (aref *vm-attr* i))))
    (setq *vm-count* (+ k 1))
    nil))

(defun vm-change (a size what state perm mask attr)
  "the blocks of [A, A + SIZE), a range of the space: their state STATE, their permission PERM, their
   attributes of MASK those of ATTR, as WHAT says (vm-set-) -> 1, or 0 when the table has no room"
  (declare (type (unsigned-byte 64) a size) (type (unsigned-byte 32) what state perm mask attr))
  (let* ((end (+ a size))
         (need (+ (if (= (aref *vm-addr* (vm-index a)) a) 0 1)
                  (if (or (>= end +as-end+) (= (aref *vm-addr* (vm-index end)) end)) 0 1))))
    (declare (type (unsigned-byte 64) end) (type (unsigned-byte 32) need))
    (if (> (+ *vm-count* need) vm-max)
      (progn
        (when (= *vm-said-full* 0)
          (setq *vm-said-full* 1)
          (say 0 "nx: the memory map has " (udec *vm-count*) " blocks of its " (udec vm-max)
               " (a limit of xspe, not of the console): a change of " (hex size 1) " bytes at " (hex a 10)
               " needs " (udec need) " more, OutOfResource"))
        0)
      (progn
        (vm-split a)
        (when (< end +as-end+) (vm-split end))
        (let ((i (vm-index a)))
          (declare (type (unsigned-byte 32) i))
          (loop while (and (< i *vm-count*) (< (aref *vm-addr* i) end)) do
            (when (logbitp 0 what) (setf (aref *vm-state* i) state))
            (when (logbitp 1 what) (setf (aref *vm-perm* i) perm))
            (when (logbitp 2 what)
              (setf (aref *vm-attr* i) (logior (logand (aref *vm-attr* i) (logand (lognot mask) ma-all))
                                               (logand attr mask))))
            (setq i (+ i 1))))
        (vm-merge)
        1))))

(defun vm-range-ok (a size state flag perm mask attr)
  "every block of [A, A + SIZE), a range of the space, has the state flag FLAG (STATE itself when FLAG is 0),
   the permission PERM (PERM-ANY: any) and, of the attributes in MASK, exactly ATTR"
  (declare (type (unsigned-byte 64) a size) (type (unsigned-byte 32) state flag perm mask attr))
  (let ((i (vm-index a)) (end (+ a size)) (ok 1))
    (declare (type (unsigned-byte 32) i ok) (type (unsigned-byte 64) end))
    (loop while (and (= ok 1) (< i *vm-count*) (< (aref *vm-addr* i) end)) do
      (let ((s (aref *vm-state* i)))
        (declare (type (unsigned-byte 32) s))
        (when (or (if (= flag 0) (/= s state) (= (logand s flag) 0))
                  (and (/= perm perm-any) (/= (aref *vm-perm* i) perm))
                  (/= (logand (aref *vm-attr* i) mask) attr))
          (setq ok 0)))
      (setq i (+ i 1)))
    (= ok 1)))

(defun vm-writable (a size)
  "[A, A + SIZE) is in the space, mapped and writable: memory the kernel writes for the program"
  (declare (type (unsigned-byte 64) a size))
  (and (vm-in-space a size)
       (let ((i (vm-index a)) (end (+ a size)) (ok 1))
         (declare (type (unsigned-byte 32) i ok) (type (unsigned-byte 64) end))
         (loop while (and (= ok 1) (< i *vm-count*) (< (aref *vm-addr* i) end)) do
           (when (or (= (aref *vm-state* i) ms-free) (= (logand (aref *vm-perm* i) perm-w) 0)) (setq ok 0))
           (setq i (+ i 1)))
         (= ok 1))))

;; the bytes of [A, A + N) that the program can read, from A on: mapped, with R
(defun vm-readable-len (a n)
  (declare (type (unsigned-byte 64) a n))
  (if (or (>= a +as-end+) (= n 0))
      0
      (let ((i (vm-index a)) (end (min (+ a n) +as-end+)) (at a))
        (declare (type (unsigned-byte 32) i) (type (unsigned-byte 64) end at))
        (loop while (and (< at end) (< i *vm-count*) (/= (aref *vm-state* i) ms-free)
                         (/= (logand (aref *vm-perm* i) perm-r) 0)) do
          (setq at (min end (vm-end i)) i (+ i 1)))
        (- at a))))

(defun vm-page-up (x)
  (declare (type (unsigned-byte 64) x))
  (logand (+ x +page-mask+) (lognot +page-mask+)))

;;; ---- the boot and the account --------------------------------------------------------------

(defun vm-module (m)
  "module M's segments in the map (ScarletNX's loader.c, protect), its bytes in the account"
  (declare (type (unsigned-byte 32) m))
  (let* ((base (aref *mod-base* m)) (size (aref *mod-size* m))
         (text (logand (aref *mod-text* m) (lognot +page-mask+)))
         (text-end (vm-page-up (+ (aref *mod-text* m) (aref *mod-text-size* m))))
         (data (max text-end (logand (aref *mod-data* m) (lognot +page-mask+)))))
    (declare (type (unsigned-byte 64) base size text text-end data))
    (when (> text-end text) (vm-change (+ base text) (- text-end text) 7 ms-code perm-rx ma-all 0))
    (when (> data text-end) (vm-change (+ base text-end) (- data text-end) 7 ms-code perm-r ma-all 0))
    (when (> size data) (vm-change (+ base data) (- size data) 7 ms-code-data perm-rw ma-all 0))
    (setq *vm-code* (+ *vm-code* size))
    nil))

(defun vm-boot (stack)
  "the map at the boot: the modules, the main thread's stack below STACK, the TLS blocks"
  (declare (type (unsigned-byte 64) stack))
  (vm-reset)
  (dotimes (m *mod-count*) (vm-module m))
  (let ((n (vm-page-up *npdm-stack*)))
    (declare (type (unsigned-byte 64) n))
    (vm-change (- stack n) n 7 ms-stack perm-rw ma-all 0)
    (setq *vm-stack* n))
  (vm-change +tls-base+ (vm-page-up (* thread-max +tls-size+)) 7 ms-tls perm-rw ma-all 0)
  nil)

(defun vm-used ()
  "the memory the process uses: its modules, its main stack, its heap, its system resource"
  (+ *vm-code* *vm-stack* *vm-heap* *npdm-sysres*))

(defun vm-total ()
  "the total memory: the application pool, at most the heap region (info.lisp's GetInfo 6)"
  (min +application-pool+ +heap-region-size+))

;;; ---- the heap ----------------------------------------------------------------------------------

(defun vm-heap-set (size)
  "the heap SIZE bytes from the heap region's base (mem_heap_set) -> the result"
  (declare (type (unsigned-byte 64) size))
  (let* ((cur *vm-heap*) (fixed (+ *vm-code* *vm-stack* *npdm-sysres*)) (total (vm-total))
         (budget (if (< fixed total) (- total fixed) 0)))
    (declare (type (unsigned-byte 64) cur fixed total budget))
    (cond ((= size cur) rc-ok)
          ((> size cur)
           (let ((a (+ +heap-region-base+ cur)) (grow (- size cur)))
             (declare (type (unsigned-byte 64) a grow))
             (cond ((> size budget) rc-limit-reached)
                   ((not (vm-range-ok a grow ms-free 0 perm-any 0 0)) rc-invalid-current-memory)
                   ((= (vm-change a grow 7 ms-normal perm-rw ma-all 0) 0) rc-out-of-resource)
                   (t (setq *vm-heap* size) rc-ok))))
          (t
           (let ((a (+ +heap-region-base+ size)) (n (- cur size)))
             (declare (type (unsigned-byte 64) a n))
             (cond ((not (vm-range-ok a n ms-normal 0 perm-rw ma-all 0)) rc-invalid-current-memory)
                   ((= (vm-change a n 7 ms-free perm-none ma-all 0) 0) rc-out-of-resource)
                   (t (host-wmem-zero a n) (setq *vm-heap* size) rc-ok)))))))

;; svcSetHeapSize
(defsvc set-heap-size
  (let ((fixed (+ *vm-code* *vm-stack*)))
    (declare (type (unsigned-byte 64) fixed))
    (cond ((or (/= (logand size #x1FFFFF) 0) (>= size +heap-size-max+)) rc-invalid-size)
          ((or (> fixed +heap-region-size+) (> size (- +heap-region-size+ fixed))) rc-out-of-memory)
          (t (let ((r (vm-heap-set size)))
               (declare (type (unsigned-byte 32) r))
               (when (= r rc-ok) (setq out-address +heap-region-base+))
               r)))))

;;; ---- permissions -------------------------------------------------------------------------------

;; svcSetMemoryPermission
(defsvc set-memory-permission
  (let ((r (shm-check-range address size)))
    (declare (type (unsigned-byte 32) r))
    (cond ((/= r rc-ok) r)
          ((and (/= perm perm-none) (/= perm perm-r) (/= perm perm-rw)) rc-invalid-new-memory-permission)
          ((or (not (vm-in-space address size))
               (not (vm-range-ok address size 0 msf-can-reprotect perm-any ma-all 0)))
           rc-invalid-current-memory)
          ((= (vm-change address size vm-set-perm 0 perm 0 0) 0) rc-out-of-resource)
          (t rc-ok))))

;; svcSetMemoryAttribute
(defsvc set-memory-attribute
  (let ((r (shm-check-range address size)))
    (declare (type (unsigned-byte 32) r))
    (cond ((/= r rc-ok) r)
          ((or (/= (logior mask attr) mask) (/= (logior mask attr ma-set-mask) ma-set-mask)) rc-invalid-combination)
          ((or (not (vm-in-space address size))
               (not (vm-range-ok address size 0 msf-can-change-attr perm-any
                                 (logand (lognot (logior ma-set-mask ma-gpu-sharable)) ma-all) 0)))
           rc-invalid-current-memory)
          ((= (vm-change address size vm-set-attr 0 0 mask attr) 0) rc-out-of-resource)
          (t rc-ok))))

;;; ---- QueryMemory -------------------------------------------------------------------------------

;; svcQueryMemory
(defsvc query-memory
  (if (not (vm-writable out-memory-info #x28))
      rc-invalid-pointer
      (let ((p out-memory-info))
        (declare (type (unsigned-byte 64) p))
        (if (>= address +as-end+)
            (progn (ww64 p +as-end+) (ww64 (+ p 8) (wrap 64 (- 0 +as-end+)))
                   (ww32 (+ p 16) ms-inaccessible) (ww32 (+ p 20) 0) (ww32 (+ p 24) 0))
            (let ((i (vm-index address)))
              (declare (type (unsigned-byte 32) i))
              (ww64 p (aref *vm-addr* i))
              (ww64 (+ p 8) (- (vm-end i) (aref *vm-addr* i)))
              (ww32 (+ p 16) (logand (aref *vm-state* i) #xFF))
              (ww32 (+ p 20) (aref *vm-attr* i))
              (ww32 (+ p 24) (aref *vm-perm* i))))
        (ww32 (+ p 28) 0) (ww32 (+ p 32) 0) (ww32 (+ p 36) 0)   ; the IPC and device references, padding
        (setq out-page-info 0)
        rc-ok)))

;;; ---- MapMemory and UnmapMemory --------------------------------------------------------------

(defun vm-in-region (a size base rsize)
  (declare (type (unsigned-byte 64) a size base rsize))
  (and (>= a base) (<= size rsize) (<= (- a base) (- rsize size))))

(defun vm-map-state (dst size)
  "the state of a view at [DST, DST + SIZE): Stack in the stack region, Normal in the alias region, else Free"
  (declare (type (unsigned-byte 64) dst size))
  (cond ((vm-in-region dst size +stack-region-base+ +stack-region-size+) ms-stack)
        ((vm-in-region dst size +alias-region-base+ +alias-region-size+) ms-normal)
        (t ms-free)))

(defun vm-map-check (dst src size)
  "MapMemory's and UnmapMemory's checks of the ranges (check_map_memory) -> the result"
  (declare (type (unsigned-byte 64) dst src size))
  (cond ((/= (logand (logior dst src) +page-mask+) 0) rc-invalid-address)
        ((or (= size 0) (/= (logand size +page-mask+) 0)) rc-invalid-size)
        ((or (<= (wrap 64 (+ dst size)) dst) (<= (wrap 64 (+ src size)) src) (not (vm-in-space src size)))
         rc-invalid-current-memory)
        ((= (vm-map-state dst size) ms-free) rc-invalid-memory-region)
        (t rc-ok)))

(defun vm-copy (from to n)
  "N bytes, whole pages, from FROM to TO in the wide space"
  (declare (type (unsigned-byte 64) from to n))
  (dotimes (i (ash n -3)) (ww64 (+ to (* 8 i)) (wr64 (+ from (* 8 i)))))
  nil)

;; svcMapMemory
(defsvc map-memory
  (let ((r (vm-map-check dst-address src-address size)) (state (vm-map-state dst-address size)))
    (declare (type (unsigned-byte 32) r state))
    (cond ((/= r rc-ok) r)
          ((or (not (vm-range-ok dst-address size ms-free 0 perm-any 0 0))
               (not (vm-range-ok src-address size 0 msf-can-alias perm-rw ma-all 0)))
           rc-invalid-current-memory)
          ((= (vm-change dst-address size 7 state perm-rw ma-all 0) 0) rc-out-of-resource)
          ((= (vm-change src-address size 6 0 perm-none ma-locked ma-locked) 0)
           (vm-change dst-address size 7 ms-free perm-none ma-all 0)
           rc-out-of-resource)
          (t (vm-copy src-address dst-address size) rc-ok))))

;; svcUnmapMemory
(defsvc unmap-memory
  (let ((r (vm-map-check dst-address src-address size)) (state (vm-map-state dst-address size)))
    (declare (type (unsigned-byte 32) r state))
    (cond ((/= r rc-ok) r)
          ((or (not (vm-range-ok src-address size 0 msf-can-alias perm-none ma-all ma-locked))
               (not (vm-range-ok dst-address size state 0 perm-any ma-locked 0)))
           rc-invalid-current-memory)
          ((= (vm-change src-address size 6 0 perm-rw ma-locked 0) 0) rc-out-of-resource)
          ((= (vm-change dst-address size 7 ms-free perm-none ma-all 0) 0)
           (vm-change src-address size 6 0 perm-none ma-locked ma-locked)
           rc-out-of-resource)
          (t (vm-copy dst-address src-address size) (host-wmem-zero dst-address size) rc-ok))))

;;; ---- transfer memory ---------------------------------------------------------------------------

(defconstant tmem-max 16)
(defconstant handle-tmem 5)      ; the handle kind: transfer memory INDEX
(declaim (type (simple-array (unsigned-byte 64) (16)) *tmem-addr* *tmem-size*)
         (type (simple-array (unsigned-byte 32) (16)) *tmem-refs*))
(defparameter *tmem-addr* (make-array 16 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *tmem-size* (make-array 16 :element-type '(unsigned-byte 64) :initial-element 0))
(defparameter *tmem-refs* (make-array 16 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *tmem-said* 0)     ; 1 once the log says that UnmapTransferMemory is not implemented

(defun tmem-reset ()
  (dotimes (i tmem-max) (setf (aref *tmem-addr* i) 0 (aref *tmem-size* i) 0 (aref *tmem-refs* i) 0))
  (setq *tmem-said* 0)
  nil)

(defun tmem-unref (m)
  "one reference to transfer memory M goes: with the last, its range is RW with no attribute again"
  (declare (type (unsigned-byte 32) m))
  (when (and (< m tmem-max) (> (aref *tmem-refs* m) 0))
    (setf (aref *tmem-refs* m) (- (aref *tmem-refs* m) 1))
    (when (= (aref *tmem-refs* m) 0)
      (vm-change (aref *tmem-addr* m) (aref *tmem-size* m) 6 0 perm-rw ma-locked 0)))
  nil)

;; svcCreateTransferMemory
(defsvc create-transfer-memory
  (let ((r (shm-check-range address size)))
    (declare (type (unsigned-byte 32) r))
    (cond ((/= r rc-ok) r)
          ((and (/= map-perm perm-none) (/= map-perm perm-r) (/= map-perm perm-rw)) rc-invalid-new-memory-permission)
          ((or (not (vm-in-space address size))
               (not (vm-range-ok address size 0 msf-can-transfer perm-rw ma-all 0)))
           rc-invalid-current-memory)
          (t
           (let ((m (dotimes (i tmem-max tmem-max) (when (= (aref *tmem-refs* i) 0) (return i)))))
             (declare (type (unsigned-byte 32) m))
             (if (= m tmem-max)
                 rc-out-of-resource
                 (let ((h (handle-new-kind handle-tmem m)))
                   (declare (type (unsigned-byte 32) h))
                   (cond ((= h 0) rc-out-of-handles)
                         ((= (vm-change address size 6 0 map-perm ma-locked ma-locked) 0)
                          (handle-close h)
                          rc-out-of-resource)
                         (t (setf (aref *tmem-addr* m) address (aref *tmem-size* m) size (aref *tmem-refs* m) 1)
                            (setq out-handle h)
                            rc-ok)))))))))

;; svcUnmapTransferMemory: a stub in ScarletNX's hos.svc, which answers NotImplemented (33) with a line in the log.
;; MapTransferMemory has no body here either, so no transfer memory is ever mapped
(defconstant rc-not-implemented #x4201)
(defsvc unmap-transfer-memory
  (when (= *tmem-said* 0)
    (setq *tmem-said* 1)
    (say 1 "kernel: UnmapTransferMemory is not implemented (as in ScarletNX): NotImplemented"))
  rc-not-implemented)

;; svcOutputDebugString: the program's text, to the log. The console gives it to a debugger, and with none it
;; returns. As [SCARLETNX] src/nx/hle/svc/svc.c (output_debug_string): 4096 bytes at most, those the program can
;; read, up to a NUL (ScarletNX's "%.*s" stops there), with no newline at the end; always Success
(defconstant debug-string-max 4096)
(defsvc output-debug-string
  (let ((n (vm-readable-len debug-str (min len debug-string-max))))
    (declare (type (unsigned-byte 64) n))
    (dotimes (i n) (when (and (= (wr8 (+ debug-str i)) 0) (> n i)) (setq n i)))
    (loop while (and (> n 0) (or (= (wr8 (+ debug-str n -1)) 10) (= (wr8 (+ debug-str n -1)) 13)))
          do (setq n (- n 1)))
    (let* ((top *stage-top*) (buf (stage-alloc (wrap 32 n))))
      (declare (type (unsigned-byte 64) top buf))
      (when (/= buf 0)
        (dotimes (i n) (mem-write 8 (+ buf i) (wr8 (+ debug-str i))))   ; as romfs.lisp stages
        (say 0 "nx: [program] " (text buf (wrap 32 n))))
      (setq *stage-top* top))
    rc-ok))
