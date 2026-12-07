;; The process's memory map and its SVCs (src/sys/horizon/kernel/vmem.lisp) on thread 0's registers, as the
;; A64 code calls them: a module of 0x7000 bytes and 0x1000 of BSS (text 0x3000, read-only data 0x2000, data
;; 0x2000), the NPDM's default stack of 1 MiB below the code base, the TLS blocks; then QueryMemory,
;; SetMemoryPermission, SetMemoryAttribute and SetHeapSize with their refusals. Each answer is checked
;; against a value worked out by hand from [SCARLETNX], not taken from xspe's output:
;;  - the blocks: src/nx/runtime/loader.c's protect (text Code RX, read-only data Code R, data and BSS
;;    CodeData RW), the main stack Stack RW; the types are the low bytes of mem.h's MS_ states (Code 3,
;;    CodeData 4, Normal 5, Stack 0xB, ThreadLocal 0xC, Inaccessible 0x10), the permissions mem.h's PERM_;
;;    from the end of the 39-bit space up one Inaccessible block (mem.c, mem_query);
;;  - the results: Switchbrew "Error codes", module 1 (InvalidSize 101 = CA01, InvalidAddress 102 = CC01,
;;    InvalidCurrentMemory 106 = D401, InvalidNewMemoryPermission 108 = D801, InvalidPointer 115 = E601,
;;    InvalidCombination 116 = E801, LimitReached 132 = 10801), in svc_mem.c's order;
;;  - the account: svc_mem.c's used_memory (the module 0x8000, the stack 0x100000, the heap, the NPDM's
;;    16 MiB of system resource) against the 3285 MiB pool (pool_of).
;; Each line: the call, its answer, and WRONG with the wanted answer when they differ.
(in-package :sys.horizon.kernel)

(defvar *fails* 0)
(defconstant +info+ #x07FFF000)      ; QueryMemory's MemoryInfo: in the main stack
(defun cpu0 () (aref *k-cpu* 0))
(defun x (i) (aref (a64-x (cpu0)) i))
(defun call (fn &rest args)
  "run the SVC FN with ARGS in X0.. -> X0, the result"
  (loop for a in args for i from 0 do (setf (aref (a64-x (cpu0)) i) a))
  (funcall fn (cpu0))
  (x 0))
(defun hexes (v) (if (listp v) (format nil "~{~X~^ ~}" v) (format nil "~X" v)))
(defun check (what got want)
  (format t "~A: ~A~:[  WRONG, want ~A~;~]~%" what (hexes got) (equal got want) (hexes want))
  (unless (equal got want) (incf *fails*)))
(defun query (a)
  "QueryMemory of A -> (result base size type attr perm)"
  (let ((r (call #'svc-query-memory +info+ 0 a)))
    (list r (wr64 +info+) (wr64 (+ +info+ 8)) (wr32 (+ +info+ 16)) (wr32 (+ +info+ 20)) (wr32 (+ +info+ 24)))))

(kernel-reset)
(setq *thr-current* 0)
(npdm-default)
(setq *npdm-sysres* #x1000000)
(setq *mod-count* 1)
(setf (aref *mod-base* 0) +code-base+ (aref *mod-size* 0) #x8000
      (aref *mod-text* 0) 0 (aref *mod-text-size* 0) #x3000 (aref *mod-ro* 0) #x3000
      (aref *mod-ro-size* 0) #x2000 (aref *mod-data* 0) #x5000 (aref *mod-data-size* 0) #x2000)
(vm-boot +code-base+)

(format t "---- the map at the boot~%")
(check "the text" (query #x08000010) '(0 #x08000000 #x3000 3 0 5))
(check "the read-only data" (query #x08003000) '(0 #x08003000 #x2000 3 0 1))
(check "the data and BSS" (query #x08007FFF) '(0 #x08005000 #x3000 4 0 3))
(check "the main stack" (query #x07F00000) '(0 #x07F00000 #x100000 #xB 0 3))
(check "the TLS blocks" (query #x06000200) '(0 #x06000000 #x8000 #xC 0 3))
(check "free after the module" (query #x08008000) (list 0 #x08008000 (- (ash 1 39) #x08008000) 0 0 0))
(check "past the space" (query (ash 1 39)) (list 0 (ash 1 39) (- (ash 1 64) (ash 1 39)) #x10 0 0))
(check "QueryMemory into free memory" (call #'svc-query-memory #x10000000 0 #x08000000) #xE601)
(check "QueryMemory into the text (read and execute)" (call #'svc-query-memory #x08000000 0 #x08000000) #xE601)

(format t "---- SetMemoryPermission~%")
(check "the data, R" (call #'svc-set-memory-permission #x08005000 #x1000 1) 0)
(check "  then" (query #x08005000) '(0 #x08005000 #x1000 4 0 1))
(check "  and the rest of the data" (query #x08006000) '(0 #x08006000 #x2000 4 0 3))
(check "the data, RW again: the blocks merge" (progn (call #'svc-set-memory-permission #x08005000 #x1000 3)
                                                     (query #x08005000))
       '(0 #x08005000 #x3000 4 0 3))
(check "the read-only data (Code: no reprotect)" (call #'svc-set-memory-permission #x08003000 #x1000 3) #xD401)
(check "free memory" (call #'svc-set-memory-permission #x10000000 #x1000 1) #xD401)
(check "RX" (call #'svc-set-memory-permission #x08005000 #x1000 5) #xD801)
(check "an address off a page" (call #'svc-set-memory-permission #x08005010 #x1000 1) #xCC01)
(check "a size of 0" (call #'svc-set-memory-permission #x08005000 0 1) #xCA01)
(check "a size off a page" (call #'svc-set-memory-permission #x08005000 #x800 1) #xCA01)
(check "a range that wraps" (call #'svc-set-memory-permission #xFFFFFFFFFFFFF000 #x2000 1) #xD401)

(format t "---- SetMemoryAttribute~%")
(check "the data, PermissionLocked" (call #'svc-set-memory-attribute #x08005000 #x1000 #x10 #x10) 0)
(check "  then" (query #x08005000) '(0 #x08005000 #x1000 4 #x10 3))
(check "  SetMemoryPermission on it" (call #'svc-set-memory-permission #x08005000 #x1000 1) #xD401)
(check "  PermissionLocked off" (progn (call #'svc-set-memory-attribute #x08005000 #x1000 #x10 0)
                                       (query #x08005000))
       '(0 #x08005000 #x3000 4 0 3))
(check "Locked (not Uncached or PermissionLocked)" (call #'svc-set-memory-attribute #x08005000 #x1000 1 1) #xE801)
(check "an attribute out of the mask" (call #'svc-set-memory-attribute #x08005000 #x1000 #x8 #x18) #xE801)
(check "the text (Code: no attribute change)" (call #'svc-set-memory-attribute #x08000000 #x1000 #x8 #x8) #xD401)

(format t "---- SetHeapSize and the account~%")
(defun heap (size)
  "SetHeapSize SIZE -> (result address)"
  (setf (aref (a64-x (cpu0)) 1) 0)
  (list (call #'svc-set-heap-size 0 size) (x 1)))
(defun used () (setf (aref (a64-x (cpu0)) 1) 7 (aref (a64-x (cpu0)) 2) #xFFFF8001 (aref (a64-x (cpu0)) 3) 0)
  (svc-get-info (cpu0)) (x 1))
(check "the memory used: the module, the stack, the system resource" (used) #x1108000)
(check "4 MiB" (heap #x400000) '(0 #x1100000000))
(check "  the heap" (query #x1100001000) '(0 #x1100000000 #x400000 5 0 3))
(check "  the memory used" (used) #x1508000)
(check "  GetInfo 22, less the system resource" (progn (setf (aref (a64-x (cpu0)) 1) 22) (svc-get-info (cpu0)) (x 1))
       #x508000)
(check "2 MiB: it shrinks" (heap #x200000) '(0 #x1100000000))
(check "  the pages that went" (query #x1100200000) (list 0 #x1100200000 (- (ash 1 39) #x1100200000) 0 0 0))
(check "1 MiB (off the 2 MiB step)" (heap #x100000) '(#xCA01 0))
(check "8 GiB (the limit)" (heap (ash 8 30)) '(#xCA01 0))
(check "3284 MiB (more than the pool leaves)" (heap (* 3284 (ash 1 20))) '(#x10801 0))
(check "the most the pool leaves, 3266 MiB" (heap (* 3266 (ash 1 20))) '(0 #x1100000000))
(check "  the memory used, within the pool" (used) (+ (* 3266 (ash 1 20)) #x1108000))
(check "a heap page locked: the heap may not shrink" (progn (call #'svc-set-memory-permission #x1100000000 #x1000 1)
                                                            (heap 0))
       '(#xD401 0))
(check "0, the page RW again" (progn (call #'svc-set-memory-permission #x1100000000 #x1000 3) (heap 0))
       '(0 #x1100000000))
(check "  the heap region free" (query #x1100000000) (list 0 #x08008000 (- (ash 1 39) #x08008000) 0 0 0))
;; the table's limit, 256 blocks (xspe's, vmem.lisp's VM-MAX): every other page of a heap of 4 MiB read-only, each
;; change 2 blocks more, until one does not fit: OutOfResource, the table unchanged, and the log names the limit
(heap #x400000)
(let ((n 0) (r 0))
  (loop for p from 0 below 1024 by 2
        do (setq r (call #'svc-set-memory-permission (+ #x1100000000 (* p #x1000)) #x1000 1))
        until (/= r 0) do (incf n))
  (check "every other heap page R until the table is full: the refusal, OutOfResource" r #xCE01)
  (check "  the table then: no more than 256 blocks, and no room for 2 more"
         (list (<= *vm-count* 256) (> (+ *vm-count* 2) 256)) '(t t))
  (check "  the changes that fitted, 2 blocks each" (<= (- 256 (* 2 n)) *vm-count*) t))
(loop for p from 0 below 1024 by 2 do (call #'svc-set-memory-permission (+ #x1100000000 (* p #x1000)) #x1000 3))
(check "the pages RW again: the heap one block" (query #x1100001000) '(0 #x1100000000 #x400000 5 0 3))
(check "0" (heap 0) '(0 #x1100000000))
;; OutputDebugString ([SCARLETNX] svc.c, output_debug_string): Success, and the text in the log up to its NUL, with
;; no newline at its end; a string past the mapped memory is cut where the memory ends
(defconstant +str+ #x07FFE000)       ; in the main stack
(defun put-bytes (a s) (loop for c across s for i from 0 do (ww8 (+ a i) (char-code c))))
(put-bytes +str+ "a line")
(ww8 (+ +str+ 6) 10) (ww8 (+ +str+ 7) 0) (put-bytes (+ +str+ 8) "not this")
(check "OutputDebugString of a buffer of 16 bytes: \"a line\", a newline, a NUL, then more"
       (call #'svc-output-debug-string +str+ 16) 0)
(put-bytes #x08007FFC "tail")
(check "OutputDebugString of 16 bytes at 4 before the BSS ends: \"tail\""
       (call #'svc-output-debug-string #x08007FFC 16) 0)
(check "OutputDebugString of free memory: an empty line" (call #'svc-output-debug-string #x09000000 16) 0)
;; MapMemory and UnmapMemory ([SCARLETNX] svc_mem.c, check_map_memory and svc_map_memory): a view in the stack region
;; is Stack, in the alias region Normal; the source has no permission and is Locked (attribute 1) meanwhile; the
;; unmap gives the view's bytes back to the source, and the view reads as zero; InvalidMemoryRegion 110 = DC01
(defconstant +h+ #x1100000000)
(defconstant +s+ #x1300000000)       ; the stack region
(check "a heap of 2 MiB" (heap #x200000) (list 0 +h+))
(ww32 +h+ #x12345678)
(check "MapMemory to an address off a page" (call #'svc-map-memory (+ +s+ 4) +h+ #x2000) #xCC01)
(check "MapMemory of size 0" (call #'svc-map-memory +s+ +h+ 0) #xCA01)
(check "MapMemory into the heap region" (call #'svc-map-memory (+ +h+ #x100000) +h+ #x2000) #xDC01)
(check "MapMemory of free memory" (call #'svc-map-memory +s+ (+ +h+ #x400000) #x2000) #xD401)
(check "MapMemory of 2 heap pages into the stack region" (call #'svc-map-memory +s+ +h+ #x2000) 0)
(check "  the view: Stack RW" (query +s+) (list 0 +s+ #x2000 #xB 0 3))
(check "  the source: Normal, Locked, no permission" (query +h+) (list 0 +h+ #x2000 5 1 0))
(check "  the view's first word" (wr32 +s+) #x12345678)
(check "MapMemory of the source again" (call #'svc-map-memory (+ +s+ #x10000) +h+ #x2000) #xD401)
(ww32 +s+ #xABCD1234)
(check "UnmapMemory with another source" (call #'svc-unmap-memory +s+ (+ +h+ #x2000) #x2000) #xD401)
(check "UnmapMemory" (call #'svc-unmap-memory +s+ +h+ #x2000) 0)
(check "  the source's first word, written through the view" (wr32 +h+) #xABCD1234)
(check "  the view's first word" (wr32 +s+) 0)
(check "  the view's type and permission" (subseq (query +s+) 3) (list 0 0 0))
(check "  the heap one block again" (query +h+) (list 0 +h+ #x200000 5 0 3))
(check "MapMemory into the alias region" (call #'svc-map-memory #x100000000 +h+ #x1000) 0)
(check "  the view: Normal RW" (query #x100000000) (list 0 #x100000000 #x1000 5 0 3))
(check "UnmapMemory from the alias region" (call #'svc-unmap-memory #x100000000 +h+ #x1000) 0)
;; CreateTransferMemory ([SCARLETNX] svc_mem.c, svc_tmem_new_impl and tmem_destroy): the range takes the permission
;; and is Locked until the last handle closes
(check "CreateTransferMemory with permission W" (call #'svc-create-transfer-memory 0 +h+ #x1000 2) #xD801)
(check "CreateTransferMemory at an address off a page" (call #'svc-create-transfer-memory 0 (+ +h+ 4) #x1000 0) #xCC01)
(check "CreateTransferMemory of free memory" (call #'svc-create-transfer-memory 0 (+ +h+ #x400000) #x1000 0) #xD401)
(check "CreateTransferMemory of a heap page, no permission" (call #'svc-create-transfer-memory 0 +h+ #x1000 0) 0)
(let ((h (x 1)))
  (check "  the page: Normal, Locked, no permission" (query +h+) (list 0 +h+ #x1000 5 1 0))
  (check "  another of the same page" (call #'svc-create-transfer-memory 0 +h+ #x1000 0) #xD401)
  (check "  its handle closed" (handle-close h) 0)
  (check "  the heap one block again" (query +h+) (list 0 +h+ #x200000 5 0 3)))
(check "CreateTransferMemory, permission R" (call #'svc-create-transfer-memory 0 +h+ #x2000 1) 0)
(let ((h (x 1)))
  (check "  the pages: R, Locked" (query +h+) (list 0 +h+ #x2000 5 1 1))
  (handle-close h))
(check "the heap freed" (heap 0) (list 0 +h+))
;; UnmapTransferMemory: NotImplemented 33 = 4201, as ScarletNX's stub answers
(check "UnmapTransferMemory" (call #'svc-unmap-transfer-memory 0 +h+ #x1000) #x4201)
;; GetSystemTick: the system counter, which does not go back
(let* ((a (call #'svc-get-system-tick)) (b (call #'svc-get-system-tick)))
  (check "GetSystemTick twice: the second not less" (>= b a) t))
;; Break and ReturnFromException ([SCARLETNX] svc.c, svc_break): a reason with bit 31 is a notice; another ends
;; the process (the log names the reason and the info's text)
(put-bytes #x07FFE100 "an assert's text")
(call #'svc-break #x80000000 #x07FFE100 16)
(check "Break with bit 31: the process goes on" *k-exit* 0)
(call #'svc-break 0 #x07FFE100 16)
(check "Break with reason 0: the process ends" *k-exit* 1)
(setq *k-exit* 0)
(call #'svc-return-from-exception #xCAFE)
(check "ReturnFromException: the process ends" *k-exit* 1)
(format t "~D wrong~%" *fails*)
