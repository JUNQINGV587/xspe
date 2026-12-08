;;;; posix.lisp - libkernel's POSIX face: files by descriptor, mmap; the process's modules and parameters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; libkernel exports the POSIX calls twice: under their names (open,
;;;; read, mmap, ...; libScePosix's too) and as the system call wrappers
;;;; (_open, _read, ...). Both return -1 and set errno on an error, where
;;;; the sce* calls (kernel.lisp) return SCE_KERNEL_ERROR_* (0x80020000 +
;;;; errno). They share kernel.lisp's descriptors: read-only files of the
;;;; game's directory (/app0), the save data mounts, the console on 1 and 2.
;;;; Memory mapped is the kernel range's (kmem-alloc); a file mapping is a
;;;; copy (nothing writes the game's files; a save data file mapped is not
;;;; written back). Names and NIDs as shadPS4's
;;;; src/core/libraries/kernel (file_system.cpp, memory.cpp, process.cpp)
;;;; declare them [SHADPS4]; flags and errno values FreeBSD's (sys/mman.h,
;;;; sys/errno.h).

(in-package :sys.orbis)

(defun posix-ret (r)
  "a kernel call's result R as POSIX's: a SCE_KERNEL_ERROR_ sets errno and gives -1"
  (declare (type u64 r))
  (if (and (>= r #x80020000) (< r #x80030000))
      (progn (set-errno (- r #x80020000)) #xFFFFFFFFFFFFFFFF)
      r))

(defmacro defposix (names params &body body)
  "the POSIX call of each of NAMES (libkernel's), BODY's kernel result through posix-ret"
  `(progn ,@(mapcar (lambda (n) `(defhle "libkernel" ,n ,params (posix-ret (progn ,@body)))) names)))

(defposix ("open" "_open") (path flags mode) (let ((fd (file-open path flags))) (if (< fd 0) (kerr fd) fd)))
(defposix ("close" "_close") (fd) (fd-close fd))
(defposix ("read" "_read") (fd buf n) (fd-read-at fd buf n))
(defposix ("write" "_write") (fd buf n) (fd-write fd buf n))
(defposix ("pread" "_pread") (fd buf n off) (if (fd-ok fd) (file-read fd buf n off) (kerr -9)))
(defposix ("pwrite" "_pwrite") (fd buf n off) (file-write fd buf n off))
(defposix ("lseek" "_lseek") (fd off whence) (fd-seek fd off whence))
(defposix ("fstat" "_fstat") (fd st) (if (fd-ok fd) (put-stat st (fd-size fd) (fd-dir fd)) (kerr -9)))
(defposix ("stat" "_stat" "lstat") (path st) (path-stat path st))
(defposix ("mkdir" "_mkdir") (path mode) (path-mkdir path))
(defposix ("unlink" "_unlink") (path) (path-unlink path))
(defposix ("fsync" "_fsync") (fd) (if (fd-ok fd) 0 (kerr -9)))

;; the platform's file system's own (the unix resolute's, as the PS3's lv2 declares them with their
;; reference implementations), declared again here
(defhost host-fs-rmdir ((path u32) (len u32)) s32 -1)
(defhost host-fs-ftruncate ((h u32) (size u64)) s32 -4)

(defun path-rmdir (path)
  "remove the empty directory guest path PATH -> 0 or a kernel error (EROFS outside a writable mount)"
  (declare (type u64 path))
  (let* ((top *stage-top*) (m (mount-of path)) (r (kerr -30)))
    (declare (type u64 r))
    (when (>= m 0)
      (let* ((p (fs-path path (wrap 32 m))) (e (host-fs-rmdir p *app-path-len*)))
        (setq r (if (< e 0) (kerr (fs-errno e)) 0))))
    (setq *stage-top* top)
    r))
(defposix ("rmdir" "_rmdir") (path) (path-rmdir path))
;; getdents(fd, buf, nbytes): a directory's entries (kernel.lisp's FD-GETDENTS); musl's readdir
(defposix ("getdents" "_getdents") (fd buf n) (fd-getdents fd buf n))
(defhle "libkernel" "sceKernelGetdents" (fd buf n) (fd-getdents fd buf n))
(defhle "libkernel" "sceKernelRmdir" (path) (path-rmdir path))

(defun fd-truncate (fd len)
  "cut or extend FD's file to LEN bytes -> 0 or a kernel error: EBADF for no descriptor, EINVAL for one
   of the game's read-only files or the console, as FreeBSD's ftruncate answers a descriptor not open
   for writing"
  (declare (type u64 fd len))
  (cond ((not (fd-ok fd)) (if (< fd 3) (kerr -22) (kerr -9)))
        ((/= (aref *fd-kind* fd) +fd-fs+) (kerr -22))
        (t (let ((e (host-fs-ftruncate (fd-h fd) len)))
             (cond ((= e 0) 0) ((= e -4) (kerr -22)) (t (kerr (fs-errno e))))))))
(defposix ("ftruncate" "_ftruncate") (fd len) (fd-truncate fd len))
(defhle "libkernel" "sceKernelFtruncate" (fd len) (fd-truncate fd len))

;; ioctl: no descriptor here is a terminal or a device a request reaches, so every request on one
;; is ENOTTY, as FreeBSD answers TIOCGWINSZ on a file or a pipe (the C library's stdio asks it of
;; standard output to choose its buffering); one on no descriptor is EBADF
(defposix ("ioctl" "_ioctl") (fd req arg)
  (if (or (< fd 3) (fd-ok fd))
      (progn (say 2 "kernel: ioctl " (udec fd) " request " (hex req 8) ": ENOTTY") (kerr -25))
      (kerr -9)))

;; fcntl: F_GETFD (1) and F_SETFD (2), the close-on-exec flag a program with no exec keeps nowhere;
;; F_GETFL (3), the access mode of the descriptor's kind (O_RDONLY 0 for standard input and the game's
;; files, O_WRONLY 1 for standard output and error, O_RDWR 2 for a writable mount's); F_SETFL (4),
;; taken with no flag kept; any other command is EINVAL, said with its number
(defposix ("fcntl" "_fcntl") (fd cmd arg)
  (cond ((not (or (< fd 3) (fd-ok fd))) (kerr -9))
        ((or (= cmd 1) (= cmd 2)) 0)
        ((= cmd 3) (cond ((= fd 0) 0) ((< fd 3) 1) ((= (aref *fd-kind* fd) +fd-fs+) 2) (t 0)))
        ((= cmd 4) (say 2 "kernel: fcntl " (udec fd) " F_SETFL " (hex arg 1) ": no flag kept") 0)
        (t (say 1 "kernel: fcntl " (udec fd) " command " (udec cmd) " has no HLE: EINVAL") (kerr -22))))

;; (fd *iov count): struct iovec {base, len}
(defun iov-each (fd iov count wr)
  (declare (type u64 fd iov count wr))
  (let ((total 0) (stop 0))
    (declare (type u64 total stop))
    (dotimes (i count)
      (when (= stop 0)
        (let* ((b (mem-read 64 (+ iov (* 16 i)) :le)) (n (mem-read 64 (+ iov (* 16 i) 8) :le))
               (r (if (= wr 1) (fd-write fd b n) (fd-read-at fd b n))))
          (cond ((>= r #x80000000) (setq stop 1) (when (= total 0) (setq total r)))
                (t (setq total (+ total r)) (when (< r n) (setq stop 1)))))))
    total))
(defposix ("readv" "_readv") (fd iov count) (iov-each fd iov count 0))
(defposix ("writev" "_writev") (fd iov count) (iov-each fd iov count 1))

(defhle "libkernel" "getpid" () 1)
(defhle "libkernel" "_getpid" () 1)

;; _exit: the process ends with STATUS, as the C library's exit leaves it after its atexit functions
(defhle "libkernel" "_exit" (status)
  (say 1 "kernel: _exit (" (udec (wrap 32 status)) ")")
  (setq *cpu-stopped* 1 *exit-code* (wrap 32 status))
  0)

;; cpuset_getaffinity (level, which, id, size, *mask): the CPUs a game's process runs on, the APU's
;; first six (the system keeps the other two; its seventh, which a game may ask for since 2015, as
;; sceKernelGetCpumode says, is not given here: it answers 0, six cores), in FreeBSD 9's cpuset_t of
;; 128 bits (CPU_LEVEL_WHICH 3, CPU_WHICH_PID 2 or CPU_WHICH_TID 1 of the current process or thread,
;; id -1); a size under 16 or over it is ERANGE, as FreeBSD 9 answers, another level or id EINVAL,
;; said with its values
(defposix ("cpuset_getaffinity") (level which id size mask)
  (cond ((/= size 16) (say 1 "kernel: cpuset_getaffinity of " (udec size) " bytes, not 16: ERANGE") (kerr -34))
        ((not (and (= level 3) (or (= which 1) (= which 2)) (= id #xFFFFFFFFFFFFFFFF)))
         (say 1 "kernel: cpuset_getaffinity level " (udec level) " which " (udec which) " id " (hex id 1)
              " has no HLE: EINVAL")
         (kerr -22))
        (t (mem-write 64 mask #x3F :le) (mem-write 64 (+ mask 8) 0 :le) 0)))

;;; ---- memory ---------------------------------------------------------------------------------
;;; MAP_FIXED #x10, MAP_ANON #x1000 (FreeBSD); a fixed address is taken as it is (the kernel's range
;;; is the guest's, nothing else maps there).

(defun do-mmap (addr len flags fd off)
  "the address mapped, or a kernel error"
  (declare (type u64 addr len flags fd off))
  (let ((p (if (and (/= addr 0) (logbitp 4 flags)) addr (kmem-alloc (page-up len #x4000) #x4000))))
    (cond ((= p 0) (kerr -12))                                ; ENOMEM
          ((logbitp 12 flags) p)
          ((fd-ok fd) (file-read fd p len off) p)
          (t (kerr -9)))))

(defposix ("mmap" "_mmap") (addr len prot flags fd off) (do-mmap addr len flags fd off))
(defposix ("munmap" "_munmap" "msync" "_msync" "mprotect" "_mprotect" "madvise" "_madvise") (addr len) 0)

;; (addr len prot flags fd off *result)
(defhle "libkernel" "sceKernelMmap" (addr len prot flags fd off)
  (let ((r (do-mmap addr len flags fd off)) (out (mem-read 64 (+ (gpr 4) 8) :le)))
    (if (and (>= r #x80020000) (< r #x80030000)) r (progn (mem-write 64 out r :le) 0))))
(defhle "libkernel" "sceKernelMprotect" (addr len prot) 0)
(defhle "libkernel" "sceKernelMtypeprotect" (addr len type prot) 0)
(defhle "libkernel" "sceKernelAvailableFlexibleMemorySize" (out)
  (mem-write 64 out (- +kmem-end+ *kmem-next*) :le)
  0)

;;; ---- the process ------------------------------------------------------------------------------

;; the executable's SCE_PROCPARAM (PT_SCE_PROCPARAM)
(defhle "libkernel" "sceKernelGetProcParam" () (aref *mod-procparam* 0))

;; struct SceKernelModuleInfo: st_size (u64, 352), name[256], 4 segments {address u64, size u32,
;; prot s32} at 264, their count (u32) at 328, a fingerprint[20]. Segment 0 the module's code, 1 the
;; rest of its image.
(defun put-module-info (m info)
  (declare (type u32 m) (type u64 info))
  (guest-zero (wrap 32 (+ info 8)) 344)
  (guest-move (wrap 32 (+ info 8)) (wrap 32 (aref *mod-name* m)) (min 255 (aref *mod-namelen* m)))
  (let ((text (if (= (aref *mod-textsz* m) 0) (aref *mod-base* m) (aref *mod-text* m))))
    (mem-write 64 (+ info 264) text :le)
    (mem-write 32 (+ info 272) (aref *mod-textsz* m) :le)
    (mem-write 32 (+ info 276) 5 :le)
    (mem-write 64 (+ info 280) (+ text (aref *mod-textsz* m)) :le)
    (mem-write 32 (+ info 288) (- (aref *mod-end* m) (+ text (aref *mod-textsz* m))) :le)
    (mem-write 32 (+ info 292) 3 :le))
  (mem-write 32 (+ info 328) 2 :le)
  0)

(defun module-of-addr (a)
  "the module whose image holds address A, or -1"
  (declare (type u64 a))
  (let ((r -1))
    (declare (type (signed-byte 32) r))
    (dotimes (m *mod-count*)
      (when (and (< r 0) (>= a (aref *mod-base* m)) (< a (aref *mod-end* m))) (setq r m)))
    r))

;; (handle *info): the module of id HANDLE (its index + 1)
(defhle "libkernel" "sceKernelGetModuleInfo" (handle info)
  (if (or (= handle 0) (> handle *mod-count*)) #x80020003 (put-module-info (wrap 32 (- handle 1)) info)))

;; struct SceKernelModuleInfoForUnwind: st_size, name[256], eh_frame_hdr_addr at 264, eh_frame_addr,
;; eh_frame_size, seg0_addr, seg0_size. The eh_frame's address from the header's eh_frame_ptr (its
;; encoding DW_EH_PE_pcrel|sdata4, #x1B, as compilers write it: LSB 3.0, 10.6.2 [LSB-EH]).
(defhle "libkernel" "sceKernelGetModuleInfoForUnwind" (addr flags info)
  (let ((m (module-of-addr addr)))
    (if (< m 0)
        #x80020003                                    ; ESRCH
        (let* ((mm (wrap 32 m)) (hdr (aref *mod-ehhdr* mm))
               (ehf (if (and (/= hdr 0) (= (mem-read 8 (+ hdr 1)) #x1B))
                        (wrap 64 (+ hdr 4 (sext 32 (mem-read 32 (+ hdr 4) :le))))
                        0)))
          (guest-zero (wrap 32 (+ info 8)) 296)
          (guest-move (wrap 32 (+ info 8)) (wrap 32 (aref *mod-name* mm)) (min 255 (aref *mod-namelen* mm)))
          (mem-write 64 (+ info 264) hdr :le)
          (mem-write 64 (+ info 272) ehf :le)
          (mem-write 64 (+ info 280) (if (= ehf 0) 0 (- (aref *mod-end* mm) ehf)) :le)
          (mem-write 64 (+ info 288) (aref *mod-text* mm) :le)
          (mem-write 64 (+ info 296) (aref *mod-textsz* mm) :le)
          0))))

(defun debug-raise (code)
  (declare (type u64 code))
  (say 0 "kernel: the program raised a debug exception (" (hex code 8) ") from "
       (hex (mem-read 64 (gpr 4) :le) 8))
  (setq *cpu-stopped* 1 *exit-code* 134)
  0)
(defhle "libkernel" "sceKernelDebugRaiseException" (code arg) (debug-raise code))
(defhle "libkernel" "sceKernelDebugRaiseExceptionOnReleaseMode" (code arg) (debug-raise code))
