;;;; ampr.lisp - the PS5's asynchronous file reads: libSceAmpr's command buffers and the kernel's APR.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A PS5 game reads its data through command buffers: it names its files by id
;;;; (sceKernelAprResolveFilepathsToIdsAndFileSizes), writes read commands into a buffer
;;;; (sceAmprAprCommandBufferReadFile) and submits it (sceKernelAprSubmitCommandBufferAndGetResult),
;;;; then waits (sceKernelAprWaitCommandBuffer). Both ends are the HLE's, so the commands are kept
;;;; here, a table of (buffer, file, destination, length, file offset), as [KYTYPS5]
;;;; src/libs/libAmpr.cpp keeps them host-side; the guest buffer only shows the console's sizes. A
;;;; submission runs at once, in order: its reads are done when the call returns.
;;;;
;;;; The command buffer object ([KYTYPS5]): its type u32 at 0, the write offset u32 at 4, the
;;;; number of commands u32 at 8, the buffer's size u32 at #xC and address u64 at #x10, #x18 bytes;
;;;; an APR buffer's two words of state follow at #x18 and #x20. A read command's record is #x14
;;;; bytes, #x18 when the file offset has more than 32 bits; its first byte #x17, the rest zero
;;;; (*unverified*: the console's encoding is not known, only the sizes). The result buffer: the
;;;; result s32, the error's offset u32. The names are [SHADPS4]'s src/core/aerolib/aerolib.inl
;;;; (their NIDs computed from them); the arguments and errors [KYTYPS5]'s. The kernel's calls answer
;;;; as a system call does: -1 and errno.
;;;;
;;;; A file id is the path's index + 1 in *APR-PATH* (ids are never given back, a path resolved
;;;; again gets its id again); a read opens the file, reads and closes it (the kernel has 64
;;;; descriptors, a game resolves hundreds of files).

(in-package :sys.orbis)                  ; the kernel's descriptors and errors (src/sys/orbis/hle)

(defconstant +apr-files+ 1024)
(defconstant +apr-path-max+ 256)
(defconstant +apr-cmds+ 4096)
(declaim (type (simple-array u8 (262144)) *apr-path*) (type (simple-array u32 (1024)) *apr-plen*)
         (type u32 *apr-count* *apr-submit*))
(defparameter *apr-path* (make-array 262144 :element-type 'u8 :initial-element 0))
(defparameter *apr-plen* (make-array 1024 :element-type 'u32 :initial-element 0))
(defparameter *apr-count* 0)
(defparameter *apr-submit* 0)
(declaim (type u64 *apr-size*))
(defparameter *apr-size* 0)

(declaim (type (simple-array u64 (4096)) *ac-cb* *ac-dst* *ac-len* *ac-off*)
         (type (simple-array u32 (4096)) *ac-id* *ac-at*) (type u32 *ac-count*))
(defparameter *ac-cb* (make-array 4096 :element-type 'u64 :initial-element 0))
(defparameter *ac-dst* (make-array 4096 :element-type 'u64 :initial-element 0))
(defparameter *ac-len* (make-array 4096 :element-type 'u64 :initial-element 0))
(defparameter *ac-off* (make-array 4096 :element-type 'u64 :initial-element 0))
(defparameter *ac-id* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *ac-at* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *ac-count* 0)

(defun apr-forget (cb)
  "the commands kept for command buffer CB dropped"
  (declare (type u64 cb))
  (let ((k 0))
    (declare (type u32 k))
    (dotimes (i *ac-count*)
      (when (/= (aref *ac-cb* i) cb)
        (setf (aref *ac-cb* k) (aref *ac-cb* i) (aref *ac-dst* k) (aref *ac-dst* i) (aref *ac-len* k) (aref *ac-len* i)
              (aref *ac-off* k) (aref *ac-off* i) (aref *ac-id* k) (aref *ac-id* i) (aref *ac-at* k) (aref *ac-at* i))
        (setq k (+ k 1))))
    (setq *ac-count* k)))

;;; ---- libSceAmpr: the command buffers ----------------------------------------------------------

(defhle "libSceAmpr" "sceAmprCommandBufferConstructor" (cb)
  (when (/= cb 0)
    (dotimes (i 3) (mem-write 64 (+ cb (* 8 i)) 0 :le))
    (apr-forget cb))
  0)
(defhle "libSceAmpr" "sceAmprCommandBufferDestructor" (cb) (apr-forget cb) 0)
;; (cb state0 state1): the APR state's two words, at #x18 and #x20 when not given
(defhle "libSceAmpr" "sceAmprAprCommandBufferConstructor" (cb s0 s1)
  (when (/= cb 0)
    (mem-write 64 (if (= s0 0) (+ cb #x18) s0) 0 :le)
    (mem-write 64 (if (= s1 0) (+ cb #x20) s1) 0 :le))
  0)
(defhle "libSceAmpr" "sceAmprAprCommandBufferDestructor" (cb) 0)
;; (cb buffer size): EINVAL for a buffer not 4-aligned or a size not a multiple of 4 or past 64 MiB;
;; EBUSY when the object has a buffer already
(defhle "libSceAmpr" "sceAmprCommandBufferSetBuffer" (cb buf size)
  (cond ((= cb 0) #x80020016)
        ((or (= buf 0) (/= (logand buf 3) 0) (= size 0) (> size #x4000000) (/= (logand size 3) 0)) #x80020016)
        ((/= (mem-read 64 (+ cb #x10) :le) 0) #x80020010)
        (t (mem-write 64 (+ cb #x10) buf :le)
           (mem-write 32 (+ cb #xC) size :le)
           (mem-write 32 (+ cb 4) 0 :le)
           (mem-write 32 (+ cb 8) 0 :le)
           (apr-forget cb)
           0)))
;; the buffer emptied (EPERM without one)
(defhle "libSceAmpr" "sceAmprCommandBufferReset" (cb)
  (if (or (= cb 0) (= (mem-read 64 (+ cb #x10) :le) 0))
      #x80020001
      (progn (mem-write 32 (+ cb 4) 0 :le)
             (mem-write 32 (+ cb 8) 0 :le)
             (apr-forget cb)
             0)))

(defun apr-record (cb size)
  "room for a record of SIZE bytes in CB's buffer: its offset written, the header advanced -> the
   record's offset, or an error (EPERM no buffer, EBUSY full)"
  (declare (type u64 cb size))
  (let ((buf (mem-read 64 (+ cb #x10) :le)) (at (mem-read 32 (+ cb 4) :le)) (cap (mem-read 32 (+ cb #xC) :le)))
    (cond ((= buf 0) #x80020001)
          ((> (+ at size) cap) #x80020010)
          (t (dotimes (i size) (mem-write 8 (+ buf at i) 0))
             (mem-write 32 (+ cb 4) (+ at size) :le)
             (mem-write 32 (+ cb 8) (+ (mem-read 32 (+ cb 8) :le) 1) :le)
             at))))

;; (cb state0 state1 id destination size file-offset): a read of SIZE bytes of file ID at the offset
(defhle "libSceAmpr" "sceAmprAprCommandBufferReadFile" (cb s0 s1 id dst size)
  (let* ((off (stack-arg 0)) (rs (if (= (ash off -32) 0) #x14 #x18)))
    (cond ((or (= cb 0) (= dst 0) (> size #x100000000) (>= off #x10000000000)) #x80020016)
          ((>= *ac-count* +apr-cmds+) #x80020010)
          (t (let ((at (apr-record cb rs)))
               (if (>= at #x80000000)
                   at
                   (let ((k *ac-count*))
                     (mem-write 8 (+ (mem-read 64 (+ cb #x10) :le) at) #x17)
                     (setf (aref *ac-cb* k) cb (aref *ac-id* k) (wrap 32 id) (aref *ac-dst* k) dst
                           (aref *ac-len* k) size (aref *ac-off* k) off (aref *ac-at* k) (wrap 32 at))
                     (setq *ac-count* (+ k 1))
                     0)))))))

;;; ---- libkernel: the files' ids, the submissions -----------------------------------------------

(defun apr-path-to (id ea)
  "file ID's guest path, NUL-terminated, at EA"
  (declare (type u32 id) (type u64 ea))
  (let ((n (aref *apr-plen* (- id 1))) (b (* (- id 1) +apr-path-max+)))
    (dotimes (i n) (mem-write 8 (+ ea i) (aref *apr-path* (+ b i))))
    (mem-write 8 (+ ea n) 0)))

(defun apr-resolve (path)
  "the id of guest path PATH, resolved (the same id for a path resolved before) -> the id, or a
   negative errno; *APR-SIZE* the file's size"
  (declare (type u64 path))
  (let ((n (cstr-len (wrap 32 path) +apr-path-max+)) (r 0))
    (declare (type u32 n r))
    (dotimes (j *apr-count*)
      (when (and (= r 0) (= (aref *apr-plen* j) n))
        (let ((same 1))
          (declare (type u32 same))
          (dotimes (i n) (when (/= (aref *apr-path* (+ (* j +apr-path-max+) i)) (mem-read 8 (+ path i))) (setq same 0)))
          (when (= same 1) (setq r (+ j 1))))))
    (let ((fd (file-open path 0)))
      (cond ((< fd 0) fd)
            ((and (= r 0) (or (>= n +apr-path-max+) (>= *apr-count* +apr-files+))) (fd-close fd) -12)   ; ENOMEM
            (t (setq *apr-size* (fd-size fd))
               (fd-close fd)
               (when (= r 0)
                 (let ((j *apr-count*))
                   (dotimes (i n) (setf (aref *apr-path* (+ (* j +apr-path-max+) i)) (mem-read 8 (+ path i))))
                   (setf (aref *apr-plen* j) n)
                   (setq *apr-count* (+ j 1) r (+ j 1))))
               r)))))

;; (paths* count *ids *sizes *error-index): each path's id and size; at the first that fails, its
;; index, its id #xFFFFFFFF, and the error
(defun apr-resolve-list (list count ids sizes err)
  (declare (type u64 list count ids sizes err))
  (if (or (= list 0) (= count 0) (> count 1024) (and (= ids 0) (= sizes 0)))
      (kerr -22)
      (let ((r 0))
        (declare (type u64 r))
        (dotimes (i count)
          (when (= r 0)
            (let ((id (apr-resolve (mem-read 64 (+ list (* 8 i)) :le))))
              (if (< id 0)
                  (progn (when (/= ids 0) (mem-write 32 (+ ids (* 4 i)) #xFFFFFFFF :le))
                         (when (/= sizes 0) (mem-write 64 (+ sizes (* 8 i)) 0 :le))
                         (when (/= err 0) (mem-write 32 err i :le))
                         (setq r (kerr id)))
                  (progn (when (/= ids 0) (mem-write 32 (+ ids (* 4 i)) id :le))
                         (when (/= sizes 0) (mem-write 64 (+ sizes (* 8 i)) *apr-size* :le)))))))
        r)))
(defposix ("sceKernelAprResolveFilepathsToIdsAndFileSizes") (list count ids sizes err)
  (apr-resolve-list list count ids sizes err))
(defposix ("sceKernelAprResolveFilepathsToIds") (list count ids err)
  (apr-resolve-list list count ids 0 err))
(defposix ("sceKernelAprGetFileSize") (id out)
  (if (or (= id 0) (> id *apr-count*) (= out 0))
      (kerr -2)
      (let* ((top *stage-top*) (p (stage-alloc (+ +apr-path-max+ 1))))
        (apr-path-to (wrap 32 id) p)
        (let ((fd (file-open p 0)))
          (setq *stage-top* top)
          (if (< fd 0) (kerr fd) (progn (mem-write 64 out (fd-size fd) :le) (fd-close fd) 0))))))

(defun apr-run (cb result out-id)
  "run the read commands of command buffer CB, in order; the result buffer and the submission id
   written -> 0, or a kernel error"
  (declare (type u64 cb result out-id))
  (if (= cb 0)
      (kerr -22)
      (let ((err 0) (at 0) (end (mem-read 32 (+ cb 4) :le)) (top *stage-top*) (p (stage-alloc (+ +apr-path-max+ 1))))
        (declare (type u32 err at))
        (dotimes (k *ac-count*)
          (when (and (= (aref *ac-cb* k) cb) (< (aref *ac-at* k) end) (= err 0))
            (let ((id (aref *ac-id* k)))
              (if (or (= id 0) (> id *apr-count*))
                  (setq err #x80020002 at (aref *ac-at* k))
                  (progn
                    (apr-path-to id p)
                    (let ((fd (file-open p 0)))
                      (if (< fd 0)
                          (setq err (kerr fd) at (aref *ac-at* k))
                          (let ((got (file-read fd (aref *ac-dst* k) (aref *ac-len* k) (aref *ac-off* k))))
                            (say 2 "apr: read " (udec got) " of file " (udec id) " at " (hex (aref *ac-off* k) 1)
                                 " to " (hex (aref *ac-dst* k) 8))
                            (fd-close fd)))))))))
        (setq *stage-top* top)
        (setq *apr-submit* (wrap 32 (max 1 (+ *apr-submit* 1))))
        (when (/= result 0)
          (mem-write 32 result err :le)
          (mem-write 32 (+ result 4) at :le))
        (when (/= out-id 0) (mem-write 32 out-id *apr-submit* :le))
        0)))
;; (cb priority *result *id); (cb priority); (cb priority *id): priorities 0 to 6
(defposix ("sceKernelAprSubmitCommandBufferAndGetResult") (cb prio result out-id)
  (if (> prio 6) (kerr -22) (apr-run cb result out-id)))
(defposix ("sceKernelAprSubmitCommandBuffer") (cb prio)
  (if (> prio 6) (kerr -22) (apr-run cb 0 0)))
(defposix ("sceKernelAprSubmitCommandBufferAndGetId") (cb prio out-id)
  (if (or (> prio 6) (= out-id 0)) (kerr -22) (apr-run cb 0 out-id)))
;; the submission is done when it returns
(defposix ("sceKernelAprWaitCommandBuffer") (id) 0)
