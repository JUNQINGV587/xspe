;;;; kernel.lisp - libkernel's HLE: memory, time, files under /app0, modules.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; What the kernel hands out lies in +kmem-base+..+kmem-end+ and
;;;; +kmem2-base+..+kmem2-end+ (params.lisp): one bump allocator serves direct
;;;; memory (an offset is its address less +kmem-base+, so mapping it is adding
;;;; it back), flexible memory and the
;;;; C library's heap (libc.lisp). Time is the guest's own: instructions run
;;;; at 1.6 GHz (the Jaguar's clock), so a run is the same each time.
;;;; Files: "/app0/..." is the game's directory, read-only, by the host's
;;;; file interface (lib/hosts.lisp); the save data mounts ("/savedataN")
;;;; and "/data", the user's folder a homebrew program writes, are host
;;;; directories, written in place ("files" below). Threads and their sleeps are
;;;; thread.lisp's. Names and NIDs as shadPS4's
;;;; src/core/libraries/kernel declares them [SHADPS4]; the errno values are
;;;; FreeBSD's (sys/errno.h), the clocks POSIX's.

(in-package :sys.orbis)

(defconstant +hle-data+ (+ +kdata-base+ #x30000))   ; the threads' blocks (thread.lisp)
(defconstant +fd-paths+ (+ +kdata-base+ #x20000))   ; a directory descriptor's host path, +fd-path-max+ bytes each
(defconstant +fd-path-max+ 512)
(defconstant +max-fds+ 64)
(defconstant +fd-first+ 3)

(declaim (type u64 *kmem-next* *kmem2-next*))
(defparameter *kmem-next* +kmem-base+)
(defparameter *kmem2-next* +kmem2-base+)

(defun kmem-alloc (size align)
  "SIZE bytes of the kernel's range, ALIGN-aligned (a power of two) -> the address, 0 when full: more
   than 256 MiB from its second part, the rest from its first (each the other when it is full)"
  (declare (type u64 size align))
  (let* ((a (max align 16))
         (p1 (logand (+ *kmem-next* (- a 1)) (lognot (- a 1))))
         (p2 (logand (+ *kmem2-next* (- a 1)) (lognot (- a 1))))
         (fit1 (<= (+ p1 size) +kmem-end+)) (fit2 (<= (+ p2 size) +kmem2-end+)))
    (declare (type u64 a p1 p2))
    (cond ((and fit1 (or (<= size #x10000000) (not fit2))) (setq *kmem-next* (+ p1 size)) p1)
          (fit2 (setq *kmem2-next* (+ p2 size)) p2)
          (t (say 1 "kernel: no memory for " (hex size 8) " bytes") 0))))

(defun set-errno (e)
  (declare (type u64 e))
  (mem-write 32 (errno-ea) e :le)
  e)

;; the guest's clock: *cpu-insns* at 1.6 GHz
(defun guest-usec () (floor *cpu-insns* 1600))
(defun guest-nsec () (floor (* *cpu-insns* 5) 8))

(defhle "libkernel" "__error" () (errno-ea))
(defhle "libkernel" "sceKernelIsNeoMode" () 0)
(defhle "libkernel" "sceKernelGetCpumode" () 0)
(defhle "libkernel" "sceKernelGetProcessTime" () (guest-usec))
(defhle "libkernel" "sceKernelReadTsc" () *cpu-insns*)
(defhle "libkernel" "sceKernelGetTscFrequency" () 1600000000)
;; the process time counter: the guest's clock, the instructions since the process began, at the rate it
;; reports, as the time-stamp counter is
(defhle "libkernel" "sceKernelGetProcessTimeCounter" () *cpu-insns*)
(defhle "libkernel" "sceKernelGetProcessTimeCounterFrequency" () 1600000000)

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
;; libSceRtc's tick: microseconds since 0001-01-01, the realtime clock's (here the guest's) plus
;; #xDCBFFEFF2BC000, the Unix epoch's; no tick, #x7FFEF9FE (shadPS4's rtc.cpp, rtc.h, rtc_error.h [SHADPS4])
(defhle "libSceRtc" "sceRtcGetCurrentTick" (tick)
  (if (= tick 0)
      #x7FFEF9FE
      (progn (mem-write 64 tick (+ (guest-usec) #xDCBFFEFF2BC000) :le) 0)))
;;; ---- memory ---------------------------------------------------------------------------------

(defhle "libkernel" "sceKernelGetDirectMemorySize" () +direct-memory-size+)

;;; The direct memory allocated, as sceKernelDirectMemoryQuery reports it: each block's offset,
;;; length and memory type. The query (offset flags *info size): the block holding the offset (flags
;;; 0) or that or the next one (1); info {start, end: offsets; memory type, s32} of 24 bytes; no
;;; block, EACCES ([KYTYPS5] src/kernel/memory.cpp). Releasing does not remove one.
(defconstant +dblocks+ 512)
(declaim (type (simple-array u64 (512)) *db-start* *db-len*) (type (simple-array u32 (512)) *db-type*)
         (type u32 *db-count*))
(defparameter *db-start* (make-array 512 :element-type 'u64 :initial-element 0))
(defparameter *db-len* (make-array 512 :element-type 'u64 :initial-element 0))
(defparameter *db-type* (make-array 512 :element-type 'u32 :initial-element 0))
(defparameter *db-count* 0)

(defun direct-alloc (len align type out)
  "LEN bytes of direct memory, ALIGN-aligned, of memory TYPE; their offset to *OUT -> 0 or EAGAIN"
  (declare (type u64 len align type out))
  (let ((p (kmem-alloc len (if (= align 0) #x4000 align))))
    (if (= p 0)
        #x80020009                       ; SCE_KERNEL_ERROR_EAGAIN
        (let ((i (min *db-count* (- +dblocks+ 1))))
          (setf (aref *db-start* i) (- p +kmem-base+) (aref *db-len* i) len (aref *db-type* i) (wrap 32 type))
          (setq *db-count* (min +dblocks+ (+ i 1)))
          (mem-write 64 out (- p +kmem-base+) :le)
          0))))

;; (start end len align type *out): the range's offset (its address less +kmem-base+)
(defhle "libkernel" "sceKernelAllocateDirectMemory" (start end len align type out)
  (direct-alloc len align type out))
;; (len align type *out): the same, anywhere in the direct memory
(defhle "libkernel" "sceKernelAllocateMainDirectMemory" (len align type out)
  (direct-alloc len align type out))

(defhle "libkernel" "sceKernelDirectMemoryQuery" (offset flags info size)
  (let ((r -1))
    (declare (type (signed-byte 32) r))
    (dotimes (i *db-count*)
      (when (and (> (+ (aref *db-start* i) (aref *db-len* i)) offset)
                 (or (= flags 1) (<= (aref *db-start* i) offset))
                 (or (< r 0) (< (aref *db-start* i) (aref *db-start* r))))
        (setq r i)))
    (cond ((or (= info 0) (/= size 24) (> flags 1) (logbitp 63 offset)) #x80020016)   ; EINVAL
          ((< r 0) #x8002000D)                                                        ; EACCES
          (t (mem-write 64 info (aref *db-start* r) :le)
             (mem-write 64 (+ info 8) (+ (aref *db-start* r) (aref *db-len* r)) :le)
             (mem-write 32 (+ info 16) (aref *db-type* r) :le)
             (mem-write 32 (+ info 20) 0 :le)
             0))))
(defhle "libkernel" "sceKernelCheckedReleaseDirectMemory" (start len) 0)
;; (*size): the flexible memory the process is given, the first part of the kernel's range
(defhle "libkernel" "sceKernelConfiguredFlexibleMemorySize" (out)
  (mem-write 64 out (- +kmem-end+ +kmem-base+) :le)
  0)
;; (addr *start *end): the thread stacks' range when ADDR lies in it, else 0 and 0
(defhle "libkernel" "sceKernelIsStack" (addr start end)
  (let ((in (and (>= addr +stack-base+) (< addr +stack-end+))))
    (when (/= start 0) (mem-write 64 start (if in +stack-base+ 0) :le))
    (when (/= end 0) (mem-write 64 end (if in +stack-end+ 0) :le))
    0))
;; no sanitizer: none enabled, no replacement functions
(defhle "libkernel" "sceKernelIsAddressSanitizerEnabled" () 0)
(defhle "libkernel" "sceKernelGetSanitizerMallocReplaceExternal" () 0)
(defhle "libkernel" "sceKernelGetSanitizerNewReplaceExternal" () 0)

;;; The ranges a program mapped or reserved, as sceKernelVirtualQuery reports them (a program walks
;;; them, asking each time for the range at or after an address). A range is its start and end, its
;;; direct memory offset, protection and kind; its name is the guest's string the call named (32
;;; bytes at most), 0 when none. Unmapping does not remove one (nothing is freed: kmem-alloc).
;;; struct SceKernelVirtualQueryInfo (72 bytes): start 0, end 8, offset 16, protection 24 (s32),
;;; memory type 28, the bits flexible 0, direct 1, stack 2, pooled 3, committed 4 at 32, the name at
;;; 36 (32 bytes); the flags 0 (the range holding the address) and 1 (that, or the next one); no
;;; range, EACCES ([KYTYPS5] src/kernel/memory.h, memory.cpp).
(defconstant +vranges+ 512)
(defconstant +vr-flexible+ 0)
(defconstant +vr-direct+ 1)
(defconstant +vr-reserved+ 2)
(declaim (type (simple-array u64 (512)) *vr-start* *vr-end* *vr-offset* *vr-name*)
         (type (simple-array u32 (512)) *vr-prot* *vr-kind*) (type u32 *vr-count*))
(defparameter *vr-start* (make-array 512 :element-type 'u64 :initial-element 0))
(defparameter *vr-end* (make-array 512 :element-type 'u64 :initial-element 0))
(defparameter *vr-offset* (make-array 512 :element-type 'u64 :initial-element 0))
(defparameter *vr-name* (make-array 512 :element-type 'u64 :initial-element 0))
(defparameter *vr-prot* (make-array 512 :element-type 'u32 :initial-element 0))
(defparameter *vr-kind* (make-array 512 :element-type 'u32 :initial-element 0))
(defparameter *vr-count* 0)

(defun vrange-add (start len offset prot kind name)
  "record the range of LEN bytes at START (the last one dropped when the table is full)"
  (declare (type u64 start len offset prot kind name))
  (when (and (/= start 0) (/= len 0))
    (let ((i (min *vr-count* (- +vranges+ 1))))
      (setf (aref *vr-start* i) start (aref *vr-end* i) (+ start len) (aref *vr-offset* i) offset
            (aref *vr-prot* i) (wrap 32 prot) (aref *vr-kind* i) (wrap 32 kind) (aref *vr-name* i) name)
      (setq *vr-count* (min +vranges+ (+ i 1)))))
  nil)

(defun vrange-find (addr next)
  "the range holding ADDR, or (NEXT 1) the first that ends after it -> its index, or -1"
  (declare (type u64 addr next))
  (let ((r -1))
    (declare (type (signed-byte 32) r))
    (dotimes (i *vr-count*)
      (when (and (> (aref *vr-end* i) addr) (or (= next 1) (<= (aref *vr-start* i) addr))
                 (or (< r 0) (< (aref *vr-start* i) (aref *vr-start* r))))
        (setq r i)))
    r))

(defhle "libkernel" "sceKernelVirtualQuery" (addr flags info size)
  (let ((i (if (or (= info 0) (/= size 72) (> flags 1)) -2 (vrange-find addr flags))))
    (cond ((= i -2) #x80020016)                                  ; EINVAL
          ((< i 0) #x8002000D)                                   ; EACCES
          (t (let ((k (aref *vr-kind* i)) (name (aref *vr-name* i)))
               (guest-zero (wrap 32 info) 72)
               (mem-write 64 info (aref *vr-start* i) :le)
               (mem-write 64 (+ info 8) (aref *vr-end* i) :le)
               (mem-write 64 (+ info 16) (aref *vr-offset* i) :le)
               (mem-write 32 (+ info 24) (aref *vr-prot* i) :le)
               (mem-write 32 (+ info 32) (case k (0 #b10001) (1 #b10010) (t 0)) :le)
               (when (/= name 0)
                 (guest-move (wrap 32 (+ info 36)) (wrap 32 name) (cstr-len (wrap 32 name) 31)))
               0)))))

;; (*addr len flags align): a range of addresses kept for later fixed mappings; MAP_FIXED (#x10)
;; takes *addr as it is
(defhle "libkernel" "sceKernelReserveVirtualRange" (addr len flags align)
  (let ((p (if (and (logbitp 4 flags) (/= (mem-read 64 addr :le) 0))
               (mem-read 64 addr :le)
               (kmem-alloc len (if (= align 0) #x4000 align)))))
    (if (= p 0)
        #x8002000C
        (progn (mem-write 64 addr p :le) (vrange-add p len 0 0 +vr-reserved+ 0) 0))))
;; (addr len name): the name of a range
(defhle "libkernel" "sceKernelSetVirtualRangeName" (addr len name)
  (let ((i (vrange-find addr 0)))
    (when (>= i 0) (setf (aref *vr-name* i) name))
    0))

;; (*addr len prot flags offset align): mapped where it was allocated
(defhle "libkernel" "sceKernelMapDirectMemory" (addr len prot flags offset align)
  (mem-write 64 addr (+ +kmem-base+ offset) :le)
  (vrange-add (+ +kmem-base+ offset) len offset prot +vr-direct+ 0)
  0)
(defhle "libkernel" "sceKernelMapNamedDirectMemory" (addr len prot flags offset align)
  (mem-write 64 addr (+ +kmem-base+ offset) :le)
  (vrange-add (+ +kmem-base+ offset) len offset prot +vr-direct+ (stack-arg 0))
  0)
(defhle "libkernel" "sceKernelReleaseDirectMemory" (start len) 0)
(defhle "libkernel" "sceKernelMunmap" (addr len) 0)

;; (*addr len prot flags): fresh pages
(defhle "libkernel" "sceKernelMapFlexibleMemory" (addr len prot flags)
  (let ((p (kmem-alloc len #x4000)))
    (mem-write 64 addr p :le)
    (vrange-add p len 0 prot +vr-flexible+ 0)
    (if (= p 0) #x8002000C 0)))      ; SCE_KERNEL_ERROR_ENOMEM
;; (*addr len prot flags name): the same, named
(defhle "libkernel" "sceKernelMapNamedFlexibleMemory" (addr len prot flags name)
  (let ((p (kmem-alloc len #x4000)))
    (mem-write 64 addr p :le)
    (vrange-add p len 0 prot +vr-flexible+ name)
    (if (= p 0) #x8002000C 0)))

;;; ---- files ----------------------------------------------------------------------------------
;;; Two kinds of descriptor. The game's directory ("/app0/...") is read-only, through the host's
;;; file interface (lib/hosts.lisp: each file read whole into the host's memory). A writable mount
;;; ("/savedata0" .. "/savedata15": savedata.lisp mounts them; "/data", always there) is a directory
;;; of the platform's file system on the host (the host-fs functions, below KIT_FS_ROOT, as the PS3's
;;; lv2 uses them), read and written in place. A descriptor keeps its kind, its host handle (+1, 0 when free), its
;;; position and (an /app0 file's) size. A directory of a writable mount opened with no write flag is
;;; a descriptor of its own (+fd-dirent+), its host path kept at +fd-paths+ for getdents, its position
;;; the next entry. Flags and errno values FreeBSD's (sys/fcntl.h, sys/errno.h).

;; the platform's guest file system (unix: below KIT_FS_ROOT; the PS3's src/sys/ps3/lv2/hosts.lisp
;; and fsdir.lisp declare them with their reference implementations, declared again here)
(defhost host-fs-open ((path u32) (len u32) (flags u32)) s32 -1)
(defhost host-fs-close ((h u32)) s32 0)
(defhost host-fs-read ((h u32) (ea u32) (n u64)) s64 0)
(defhost host-fs-write ((h u32) (ea u32) (n u64)) s64 n)
(defhost host-fs-seek ((h u32) (off s64) (whence u32)) s64 off)
(defhost host-fs-size ((h u32)) s64 0)
(defhost host-fs-stat ((path u32) (len u32)) s64 -1)
(defhost host-fs-mkdir ((path u32) (len u32)) s32 0)
(defhost host-fs-unlink ((path u32) (len u32)) s32 -1)
(defhost host-fs-dirent ((path u32) (len u32) (index u32) (name u32) (max u32)) s32 -1)
(defconstant +host-fs-isdir+ -3)        ; host-fs-stat, -open: a directory
(defconstant +host-fs-dirent-dir+ #x10000)

(declaim (type (simple-array u64 (64)) *fd-host* *fd-pos* *fd-size* *fd-kind*))
(defparameter *fd-host* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *fd-pos* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *fd-size* (make-array 64 :element-type 'u64 :initial-element 0))
(defparameter *fd-kind* (make-array 64 :element-type 'u64 :initial-element 0))
(defconstant +fd-app+ 0)
(defconstant +fd-fs+ 1)
(defconstant +fd-dirent+ 3)              ; a directory of a writable mount (getdents)
(defconstant +fd-sock+ 2)                ; a socket (net.lisp): the network state's id + 1

;; the writable mounts: "/savedataN" is the host-fs directory kept at *mount-path* + 256 N (its
;; length in *mount-len*, 0 when not mounted); "/data" is mount +data-mount+, past them, the host-fs
;; directory "/ps4/data", made the first time a path names it
(defconstant +max-mounts+ 16)
(defconstant +data-mount+ 16)
(declaim (type u32 *data-made*))
(defparameter *data-made* 0)
(declaim (type (simple-array u32 (16)) *mount-len*) (type (simple-array u8 (4096)) *mount-path*)
         (type u32 *app-path-len*))
(defparameter *mount-len* (make-array 16 :element-type 'u32 :initial-element 0))
(defparameter *mount-path* (make-array 4096 :element-type 'u8 :initial-element 0))
(defparameter *app-path-len* 0)

(defun mount-set (n ea len)
  "mount N is the host-fs directory named by the LEN bytes at guest EA (LEN 0: unmounted)"
  (declare (type u32 n len) (type u64 ea))
  (dotimes (i (min len 255)) (setf (aref *mount-path* (+ (* 256 n) i)) (mem-read 8 (+ ea i))))
  (setf (aref *mount-len* n) (min len 255))
  nil)

(defun data-make ()
  "the host-fs directory of \"/data\", made once"
  (when (= *data-made* 0)
    (let* ((top *stage-top*) (buf (stage-alloc 16)) (n (put-literal buf "/ps4")))
      (host-fs-mkdir (wrap 32 buf) n)
      (host-fs-mkdir (wrap 32 buf) (+ n (put-literal (+ buf n) "/data")))
      (setq *stage-top* top *data-made* 1)))
  nil)

(defun mount-of (path)
  "the mount guest path PATH names (\"/savedataN\" or \"/data\", then the end or a slash) -> its
   number, or -1"
  (declare (type u64 path))
  (let ((r -1))
    (declare (type (signed-byte 32) r))
    (when (and (bytes= path "/data") (or (= (mem-read 8 (+ path 5)) 0) (= (mem-read 8 (+ path 5)) 47)))
      (data-make)
      (setq r +data-mount+))
    (when (bytes= path "/savedata")
      (let* ((d0 (mem-read 8 (+ path 9))) (d1 (mem-read 8 (+ path 10)))
             (two (and (>= d1 48) (<= d1 57))) (n (if two (+ (* 10 (- d0 48)) (- d1 48)) (- d0 48)))
             (after (mem-read 8 (+ path (if two 11 10)))))
        (when (and (>= d0 48) (<= d0 57) (or (= after 0) (= after 47)) (< n +max-mounts+)
                   (/= (aref *mount-len* n) 0))
          (setq r n))))
    r))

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
    (app-path-fold buf *app-path-len*)
    buf))

(defun host-exists (buf len)
  "1 when the host has a file or directory named by the LEN bytes at BUF"
  (declare (type u32 buf len))
  (let ((h (host-file-open buf len)))
    (if (< h 0) 0 (progn (host-file-close h) 1))))

(defun byte-fold (b) (declare (type u32 b)) (if (and (>= b 65) (<= b 90)) (+ b 32) b))

;;; The game's files are found whatever the case of the name a game asks for: a PS5 game's
;;; Il2CppUserAssemblies.prx is Il2cppUserAssemblies.prx in its folder. The host path's
;;; components past the game's directory that are not there as given are matched to their
;;; directory's entries with ASCII case folded, and rewritten in place (their lengths are the same).
;;; [KYTYPS5] src/kernel/fileSystem.cpp resolves guest paths so (ResolvePathIgnoringCase).
(defun app-path-fold (buf len)
  (declare (type u32 buf len))
  (when (= (host-exists buf len) 0)
    (let ((start (+ *game-dir-len* 1)) (name (stage-alloc 256)) (more 1))
      (declare (type u32 start more))
      (loop while (and (= more 1) (< start len))
            do (let ((end start))
                 (declare (type u32 end))
                 (loop while (and (< end len) (/= (mem-read 8 (+ buf end)) 47)) do (setq end (+ end 1)))
                 (when (= (host-exists buf end) 0)
                   (let ((k 0) (found 0) (cl (- end start)))
                     (declare (type u32 k found cl))
                     (loop while (and (= found 0) (< k 65536))
                           do (let ((r (host-file-dirent buf (- start 1) k name 255)))
                                (if (<= r 0)
                                    (setq k 65536)
                                    (progn
                                      (when (= (logand r #xFFFF) cl)
                                        (let ((same 1))
                                          (declare (type u32 same))
                                          (dotimes (i cl)
                                            (when (/= (byte-fold (mem-read 8 (+ name i)))
                                                      (byte-fold (mem-read 8 (+ buf start i))))
                                              (setq same 0)))
                                          (when (= same 1)
                                            (guest-move (+ buf start) name cl)
                                            (setq found 1))))
                                      (setq k (+ k 1))))))
                     (when (= found 0) (setq more 0))))
                 (setq start (+ end 1)))))))

(defun fs-path (path m)
  "the host-fs path of guest path PATH under mount M in the staging area -> its address;
   *APP-PATH-LEN* its length"
  (declare (type u64 path) (type u32 m))
  (let* ((n (cstr-len (wrap 32 path) 1024)) (buf (stage-alloc 2048)) (data (= m +data-mount+))
         (len (if data 9 (aref *mount-len* m))) (skip (cond (data 5) ((>= m 10) 11) (t 10))))
    (declare (type u32 n len skip))
    (if data
        (put-literal buf "/ps4/data")
        (dotimes (i len) (mem-write 8 (+ buf i) (aref *mount-path* (+ (* 256 m) i)))))
    (guest-move (+ buf len) (wrap 32 (+ path skip)) (- n skip))
    (setq *app-path-len* (+ len (- n skip)))
    buf))

(defun fs-errno (e)
  "a host-fs error -> the kernel's (kerr) errno, negative"
  (declare (type (signed-byte 64) e))
  (case e (-1 -2) (-2 -17) (-3 -21) (-4 -9) (-6 -24) (-7 -22) (-8 -20) (-9 -66) (t -5)))

(defun fd-free ()
  "a free descriptor, or -1"
  (let ((fd -1))
    (declare (type (signed-byte 32) fd))
    (loop for i from +fd-first+ below +max-fds+
          do (when (and (< fd 0) (= (aref *fd-host* i) 0)) (setq fd i)))
    fd))

(defun file-open (path flags)
  "open guest path PATH (FreeBSD's open flags: O_WRONLY 1, O_RDWR 2, O_APPEND 8, O_CREAT #x200,
   O_TRUNC #x400, O_EXCL #x800) -> a descriptor, or a negative errno"
  (declare (type u64 path flags))
  (let* ((top *stage-top*) (m (mount-of path)) (fd (fd-free)) (r -2))
    (declare (type (signed-byte 32) fd) (type (signed-byte 64) r))
    (cond
      ((< fd 0) (setq r -24))                                     ; EMFILE
      ((>= m 0)
       (let* ((p (fs-path path (wrap 32 m)))
              (hf (logior (logand flags 3) (if (logbitp 9 flags) #o100 0) (if (logbitp 11 flags) #o200 0)
                          (if (logbitp 10 flags) #o1000 0) (if (logbitp 3 flags) #o2000 0)))
              (h (host-fs-open p *app-path-len* (wrap 32 hf))))
         (say 2 "kernel: open " (text (wrap 32 path) (cstr-len (wrap 32 path) 1024)) " flags " (hex flags 1)
              " -> " (dec h))
         (cond ((and (= h +host-fs-isdir+) (= (logand flags 3) 0))
                ;; a directory, to list: its host path kept, its position the next entry
                (if (> *app-path-len* +fd-path-max+)
                    (setq r -63)                                    ; ENAMETOOLONG
                    (let ((at (+ +fd-paths+ (* fd +fd-path-max+))))
                      (dotimes (i *app-path-len*) (mem-write 8 (+ at i) (mem-read 8 (+ p i))))
                      (setf (aref *fd-host* fd) 1 (aref *fd-pos* fd) 0 (aref *fd-size* fd) *app-path-len*
                            (aref *fd-kind* fd) +fd-dirent+)
                      (setq r fd))))
               ((< h 0) (setq r (fs-errno h)))
               (t (setf (aref *fd-host* fd) (+ h 1) (aref *fd-pos* fd) 0 (aref *fd-size* fd) 0
                        (aref *fd-kind* fd) +fd-fs+)
                  (setq r fd)))))
      (t
       (let* ((p (app-path path)) (h (host-file-open p *app-path-len*)))
         (say 2 "kernel: open " (text (wrap 32 path) (cstr-len (wrap 32 path) 1024)) " -> " (dec h))
         (when (>= h 0)
           (setf (aref *fd-host* fd) (+ h 1) (aref *fd-pos* fd) 0
                 (aref *fd-size* fd) (max 0 (host-file-size h)) (aref *fd-kind* fd) +fd-app+)
           (setq r fd)))))
    (setq *stage-top* top)
    r))

(defun fd-ok (fd) (declare (type u64 fd)) (and (< fd +max-fds+) (/= (aref *fd-host* fd) 0)))
(defun fd-h (fd) (declare (type u64 fd)) (wrap 32 (- (aref *fd-host* fd) 1)))

(defun fd-size (fd)
  (declare (type u64 fd))
  (cond ((= (aref *fd-kind* fd) +fd-fs+) (max 0 (host-fs-size (fd-h fd))))
        ((= (aref *fd-kind* fd) +fd-dirent+) 512)  ; a directory's size as UFS gives its first block
        (t (aref *fd-size* fd))))

(defun fd-dir (fd)
  "1 when FD is a directory (an /app0 one, whose reading fails, or a mount's), 2 when it is a socket, else 0"
  (declare (type u64 fd))
  (let* ((top *stage-top*) (b (stage-alloc 16))
         (r (cond ((= (aref *fd-kind* fd) +fd-sock+) 2)
                  ((= (aref *fd-kind* fd) +fd-dirent+) 1)
                  ((and (= (aref *fd-kind* fd) +fd-app+) (< (host-file-read (fd-h fd) 0 (wrap 32 b) 1) 0)) 1)
                  (t 0))))
    (setq *stage-top* top)
    r))

(defun file-read (fd buf n off)
  "N bytes of FD at OFF into BUF -> the bytes read"
  (declare (type u64 fd buf n off))
  (let ((r (if (= (aref *fd-kind* fd) +fd-fs+)
               (if (< (host-fs-seek (fd-h fd) off 0) 0) -1 (host-fs-read (fd-h fd) (wrap 32 buf) n))
               (host-file-read (fd-h fd) off (wrap 32 buf) (wrap 32 (min n #xFFFFFFFF))))))
    (if (< r 0) 0 r)))

(defun file-write (fd buf n off)
  "N bytes of BUF to FD at OFF -> the bytes written, or a kernel error (EBADF for an /app0 file)"
  (declare (type u64 fd buf n off))
  (cond ((or (= fd 1) (= fd 2)) (host-write-bytes (wrap 32 buf) (wrap 32 n)) n)
        ((not (and (fd-ok fd) (= (aref *fd-kind* fd) +fd-fs+))) (kerr -9))
        (t (let ((r (if (< (host-fs-seek (fd-h fd) off 0) 0) -5 (host-fs-write (fd-h fd) (wrap 32 buf) n))))
             (if (< r 0) (kerr (fs-errno r)) r)))))

(defun fd-close (fd)
  (declare (type u64 fd))
  (if (fd-ok fd)
      (progn (cond ((= (aref *fd-kind* fd) +fd-fs+) (host-fs-close (fd-h fd)))
                   ((= (aref *fd-kind* fd) +fd-dirent+))
                   ((= (aref *fd-kind* fd) +fd-sock+) (net-close (fd-h fd)) (onet-woken))
                   (t (host-file-close (fd-h fd))))
             (setf (aref *fd-host* fd) 0)
             0)
      (kerr -9)))

(defun fd-read-at (fd buf n)
  "read N bytes into BUF at FD's position, which moves -> the bytes read, or a kernel error"
  (declare (type u64 fd buf n))
  (cond ((not (fd-ok fd)) (kerr -9))
        ((= (aref *fd-kind* fd) +fd-dirent+) (kerr -21))           ; EISDIR: getdents lists it
        (t (let ((r (if (= (aref *fd-kind* fd) +fd-sock+) (sock-read fd buf n) (file-read fd buf n (aref *fd-pos* fd)))))
             (setf (aref *fd-pos* fd) (+ (aref *fd-pos* fd) r))
             r))))

(defun fd-getdents (fd buf n)
  "getdents(2): FD's next entries, from its position, as FreeBSD 9's records (d_fileno u32, d_reclen u16,
   d_type u8: 4 a directory, 8 a file; d_namlen u8; the name, a NUL, zeros to a multiple of 4) in the N
   bytes at BUF, \".\" and \"..\" first, then the host directory's entries by name -> the bytes written, 0
   past the last, or a kernel error: EBADF for no descriptor, EINVAL for one that is no directory or a
   buffer too small for the next record"
  (declare (type u64 fd buf n))
  (if (not (fd-ok fd))
      (kerr -9)
      (if (/= (aref *fd-kind* fd) +fd-dirent+)
          (kerr -22)
          (let* ((top *stage-top*) (name (stage-alloc 256)) (path (+ +fd-paths+ (* fd +fd-path-max+)))
                 (used 0) (more 1) (full 0))
            (declare (type u64 used more full))
            (loop while (and (= more 1) (= full 0))
                  do (let* ((i (aref *fd-pos* fd))
                            (e (cond ((< i 2)
                                      (mem-write 8 name 46) (mem-write 8 (+ name 1) 46)
                                      (+ i 1 +host-fs-dirent-dir+))
                                     (t (host-fs-dirent (wrap 32 path) (wrap 32 (aref *fd-size* fd)) (wrap 32 (- i 2))
                                                        (wrap 32 name) 255)))))
                       (declare (type (signed-byte 64) e))
                       (if (< e 0)
                           (setq more 0)
                           (let* ((k (logand e #xFFFF)) (rec (logand (+ 8 k 1 3) (lognot 3))) (at (+ buf used)))
                             (if (> (+ used rec) n)
                                 (setq full 1)
                                 (progn
                                   (guest-zero (wrap 32 at) (wrap 32 rec))
                                   (mem-write 32 at (+ i 1) :le)
                                   (mem-write 16 (+ at 4) rec :le)
                                   (mem-write 8 (+ at 6) (if (/= (logand e +host-fs-dirent-dir+) 0) 4 8))
                                   (mem-write 8 (+ at 7) k)
                                   (dotimes (j k) (mem-write 8 (+ at 8 j) (mem-read 8 (+ name j))))
                                   (setq used (+ used rec))
                                   (setf (aref *fd-pos* fd) (+ i 1))))))))
            (setq *stage-top* top)
            (if (and (= used 0) (= full 1)) (kerr -22) used)))))

(defun fd-write (fd buf n)
  "write N bytes of BUF at FD's position (the console on 1 and 2) -> the bytes written, or an error"
  (declare (type u64 fd buf n))
  (let ((r (if (and (fd-ok fd) (= (aref *fd-kind* fd) +fd-sock+))
               (sock-write fd buf n)
               (file-write fd buf n (if (fd-ok fd) (aref *fd-pos* fd) 0)))))
    (when (and (fd-ok fd) (< r #x80000000)) (setf (aref *fd-pos* fd) (+ (aref *fd-pos* fd) r)))
    r))

(defun fd-seek (fd off whence)
  (declare (type u64 fd off whence))
  (if (fd-ok fd)
      (let ((p (case whence (0 off) (1 (+ (aref *fd-pos* fd) off)) (t (+ (fd-size fd) off)))))
        (setf (aref *fd-pos* fd) (wrap 64 p))
        (wrap 64 p))
      (kerr -9)))

;; the kernel's errors: SCE_KERNEL_ERROR_ base 0x80020000 + errno
(defun kerr (e) (declare (type (signed-byte 64) e)) (+ #x80020000 (- e)))

;; struct stat (FreeBSD's, the PS4's): st_mode at 8 (u16), st_size at 72 (s64), st_blksize at 88
(defun put-stat (st size dir)
  (declare (type u64 st size dir))
  (guest-zero (wrap 32 st) 120)
  (mem-write 16 (+ st 8) (case dir (1 #o040777) (2 #o140777) (t #o100666)) :le)
  (mem-write 64 (+ st 72) size :le)
  (mem-write 32 (+ st 88) #x4000 :le)
  0)

(defun path-stat (path st)
  "stat guest path PATH into ST -> 0 or a kernel error"
  (declare (type u64 path st))
  (let* ((top *stage-top*) (m (mount-of path)) (r 0))
    (declare (type u64 r))
    (if (>= m 0)
        (let* ((p (fs-path path (wrap 32 m))) (s (host-fs-stat p *app-path-len*)))
          (setq r (cond ((= s +host-fs-isdir+) (put-stat st 0 1))
                        ((< s 0) (kerr (fs-errno s)))
                        (t (put-stat st s 0)))))
        ;; an /app0 directory opens too: reading it fails (EISDIR)
        (let ((fd (file-open path 0)))
          (if (< fd 0)
              (setq r (kerr fd))
              (let* ((size (aref *fd-size* fd)) (dir (fd-dir fd)))
                (fd-close fd)
                (setq r (put-stat st (if (= dir 1) 0 size) dir))))))
    (setq *stage-top* top)
    r))

(defun path-mkdir (path)
  (declare (type u64 path))
  (let* ((top *stage-top*) (m (mount-of path)) (r (kerr -30)))   ; EROFS
    (declare (type u64 r))
    (when (>= m 0)
      (let* ((p (fs-path path (wrap 32 m))) (e (host-fs-mkdir p *app-path-len*)))
        (setq r (if (< e 0) (kerr (fs-errno e)) 0))))
    (setq *stage-top* top)
    r))

(defun path-unlink (path)
  (declare (type u64 path))
  (let* ((top *stage-top*) (m (mount-of path)) (r (kerr -30)))
    (declare (type u64 r))
    (when (>= m 0)
      (let* ((p (fs-path path (wrap 32 m))) (e (host-fs-unlink p *app-path-len*)))
        (setq r (if (< e 0) (kerr (fs-errno e)) 0))))
    (setq *stage-top* top)
    r))

(defhle "libkernel" "sceKernelOpen" (path flags mode)
  (let ((fd (file-open path flags))) (if (< fd 0) (kerr fd) fd)))
(defhle "libkernel" "sceKernelClose" (fd) (fd-close fd))
(defhle "libkernel" "sceKernelRead" (fd buf n) (fd-read-at fd buf n))
(defhle "libkernel" "sceKernelPread" (fd buf n off)
  (if (fd-ok fd) (file-read fd buf n off) (kerr -9)))
(defhle "libkernel" "sceKernelWrite" (fd buf n) (fd-write fd buf n))
(defhle "libkernel" "sceKernelPwrite" (fd buf n off) (file-write fd buf n off))
(defhle "libkernel" "sceKernelLseek" (fd off whence) (fd-seek fd off whence))
(defhle "libkernel" "sceKernelFstat" (fd st)
  (if (fd-ok fd) (put-stat st (fd-size fd) (fd-dir fd)) (kerr -9)))
(defhle "libkernel" "sceKernelStat" (path st) (path-stat path st))
(defhle "libkernel" "sceKernelMkdir" (path mode) (path-mkdir path))
(defhle "libkernel" "sceKernelUnlink" (path) (path-unlink path))
(defhle "libkernel" "sceKernelFsync" (fd) (if (fd-ok fd) 0 (kerr -9)))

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

(defun module-find (path)
  "the loaded module whose file name is guest path PATH's (after its last slash) -> its index, or -1"
  (declare (type u64 path))
  (let* ((len (cstr-len (wrap 32 path) 1024)) (s 0) (r -1))
    (declare (type u32 len s) (type (signed-byte 32) r))
    (dotimes (i len) (when (= (mem-read 8 (+ path i)) 47) (setq s (+ i 1))))
    (dotimes (m *mod-count*)
      (when (and (< r 0) (= (aref *mod-namelen* m) (- len s)))
        (let ((same 1))
          (declare (type u32 same))
          (dotimes (i (- len s))
            (when (/= (mem-read 8 (+ (aref *mod-name* m) i)) (mem-read 8 (+ path s i))) (setq same 0)))
          (when (= same 1) (setq r m)))))
    r))

;; A module already loaded is not loaded again: its id comes back and nothing starts (FreeBSD's
;; dlopen(3) of a loaded object; shadPS4's Linker::LoadAndStartModule, FindByName). Unity asks again
;; for each plugin it looks up; copies would each keep their own state.
(defhle "libkernel" "sceKernelLoadStartModule" (path argc argv flags opt res)
  (load-start-module path argc argv 1))

(defun load-start-module (path argc argv id)
  "load and start guest path PATH (argc, argv) -> what the caller gets: when ID is 1 the module's id,
   else 0; an error when there is no such module. The start runs as guest code after the HLE call
   returns into it (above)"
  (declare (type u64 path argc argv) (type u32 id))
  (let* ((old (module-find path)) (top *stage-top*)
         (p (if (>= old 0) 0 (app-path path))) (m (if (>= old 0) -1 (module-load p *app-path-len*))))
    (setq *stage-top* top)
    (cond
      ((>= old 0) (if (= id 1) (+ old 1) 0))
      ((< m 0)
       (say 1 "kernel: no module " (text (wrap 32 path) (cstr-len (wrap 32 path) 256)))
       #x80020002)
      (t
       (let* ((mm (wrap 32 m)) (a (module-start-addr mm)))
         (module-say mm)
         (link-module mm)
         (say 1 "orbis: start " (text (wrap 32 (aref *mod-name* mm)) (aref *mod-namelen* mm)) " at " (hex a 8))
         (setq *start-id* (if (= id 1) (+ mm 1) 0))
         (cpu-push 0)
         (cpu-push (+ +thunk-base+ (* 16 (hle-resolve 0 (orbis-nid "_kit_start_done")))))
         (cpu-push a)
         (setf (gpr 7) argc (gpr 6) argv (gpr 2) 0)
         0)))))

;; (handles* n *count): the loaded modules' ids
(defhle "libkernel" "sceKernelGetModuleList" (out n count)
  (let ((k (min n *mod-count*)))
    (dotimes (i k) (mem-write 32 (+ out (* 4 i)) (+ i 1) :le))
    (mem-write 64 count k :le)
    0))

;; (handle symbol *addr): the address module HANDLE - 1 exports for SYMBOL's NID; handle 0 is the
;; executable's, as module 1 (a Unity game asks the executable for its exports so: [KYTYPS5]
;; src/libs/libKernel.cpp, KernelDlsym, has handle 0 for the program). No such module: ESRCH
(defhle "libkernel" "sceKernelDlsym" (handle sym out)
  (let ((m (if (= handle 0) 0 (- handle 1))) (nid (nid-of sym (cstr-len (wrap 32 sym) 240))) (r 0))
    (declare (type u64 m r))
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
