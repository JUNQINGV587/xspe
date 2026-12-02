;;;; posix.lisp - libkernel's POSIX face: files by descriptor, mmap; the process's modules and parameters.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; libkernel exports the POSIX calls twice: under their names (open,
;;;; read, mmap, ...; libScePosix's too) and as the system call wrappers
;;;; (_open, _read, ...). Both return -1 and set errno on an error, where
;;;; the sce* calls (kernel.lisp) return SCE_KERNEL_ERROR_* (0x80020000 +
;;;; errno). They share kernel.lisp's descriptors: read-only files of the
;;;; game's directory (/app0), the console on 1 and 2. Memory mapped is
;;;; the kernel range's (kmem-alloc); a file mapping is a copy, as nothing
;;;; writes the game's files. Names and NIDs as shadPS4's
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

(defun fd-read-at (fd buf n)
  (declare (type u64 fd buf n))
  (if (fd-ok fd)
      (let ((r (file-read fd buf n (aref *fd-pos* fd))))
        (setf (aref *fd-pos* fd) (+ (aref *fd-pos* fd) r))
        r)
      (kerr -9)))

(defun fd-write (fd buf n)
  (declare (type u64 fd buf n))
  (if (or (= fd 1) (= fd 2)) (progn (host-write-bytes (wrap 32 buf) (wrap 32 n)) n) (kerr -9)))

(defposix ("open" "_open") (path flags mode) (let ((fd (file-open path))) (if (< fd 0) (kerr fd) fd)))
(defposix ("close" "_close") (fd)
  (if (fd-ok fd)
      (progn (host-file-close (wrap 32 (- (aref *fd-host* fd) 1))) (setf (aref *fd-host* fd) 0) 0)
      (kerr -9)))
(defposix ("read" "_read") (fd buf n) (fd-read-at fd buf n))
(defposix ("write" "_write") (fd buf n) (fd-write fd buf n))
(defposix ("pread" "_pread") (fd buf n off) (if (fd-ok fd) (file-read fd buf n off) (kerr -9)))
(defposix ("lseek" "_lseek") (fd off whence)
  (if (fd-ok fd)
      (let ((p (case whence (0 off) (1 (+ (aref *fd-pos* fd) off)) (t (+ (aref *fd-size* fd) off)))))
        (setf (aref *fd-pos* fd) (wrap 64 p))
        (wrap 64 p))
      (kerr -9)))
(defposix ("fstat" "_fstat") (fd st) (if (fd-ok fd) (put-stat st (aref *fd-size* fd)) (kerr -9)))
(defposix ("stat" "_stat" "lstat") (path st)
  (let ((fd (file-open path)))
    (if (< fd 0)
        (kerr fd)
        (let ((size (aref *fd-size* fd)))
          (host-file-close (wrap 32 (- (aref *fd-host* fd) 1)))
          (setf (aref *fd-host* fd) 0)
          (put-stat st size)))))
(defposix ("mkdir" "_mkdir") (path mode) (kerr -30))      ; EROFS
(defposix ("unlink" "_unlink") (path) (kerr -30))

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
