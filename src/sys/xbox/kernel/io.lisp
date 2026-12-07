;;;; io.lisp - files: the object names, the drive letters, the disc (XDVDFS) and the hard disk (host directories).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; An object name (OBJECT_ATTRIBUTES [NXDK]: RootDirectory at 0, ObjectName
;;;; a PANSI_STRING at 4) is resolved to a device and a path on it:
;;;;
;;;;   "\??\X:..." or "X:..."              the drive letter's target (IoCreateSymbolicLink), then the rest
;;;;   "\Device\CdRom0\..."                the disc image (lib XDVDFS), read only
;;;;   "\Device\Harddisk0\PartitionN\..."  the host directory "xbox/hdd/partitionN/..." below --fs-root,
;;;;                                       the path in lower case (N 1 to 5)
;;;;   "\Device\Harddisk0\Partition0"     the disk itself from its first byte: its config area,
;;;;                                       the host file "xbox/hdd/partition0" of +CONFIG-AREA+ bytes
;;;;
;;;; Partition0 is the disk with no file system: its first 0x80000 bytes are
;;;; the config area, before the first partition (the cache partition 3)
;;;; [XBOXDEVWIKI-HDD]. The XAPI keeps its cache partitions' table there and
;;;; reads it before it gives the program its Z:. A read or write past the
;;;; config area (the partitions' bytes, which are host directories here) is
;;;; refused by name.
;;;;
;;;; A partition opened itself ("\Device\Harddisk0\PartitionN", no name
;;;; below it) is a volume: NtDeviceIoControlFile gives its geometry and its
;;;; place on the disk (the table below). Its sectors are not described (its
;;;; file system is the host directory, not FATX): a read gives zeros and a
;;;; write is dropped, both said one time. The XAPI formats its cache
;;;; partition so; the directory keeps its files *(a format empties it on the
;;;; console)*.
;;;;
;;;; A name relative to a RootDirectory handle is joined to that file's path.
;;;; At boot D: is "\Device\CdRom0", the directory of the running XBE
;;;; *(unverified: the kernel's own link for the launched title)*; the
;;;; program's XAPI makes T:, U: and Z: itself with IoCreateSymbolicLink, to
;;;; directories of partition 1 and to a cache partition.
;;;;
;;;; The I/O is synchronous: each call has its result when it returns. A
;;;; file's object (its handle's body, obj.lisp) is a notification event,
;;;; signaled, so a wait on the handle returns at once; the Event argument of
;;;; a read or write is set at its end. An APC routine given to a read or a
;;;; write is not called: said one time.

(in-package :sys.xbox.kernel)

(defhost host-fs-open ((path u32) (len u32) (flags u32)) s32 -1)
(defhost host-fs-close ((h u32)) s32 0)
(defhost host-fs-read ((h u32) (ea u32) (n u64)) s64 0)
(defhost host-fs-write ((h u32) (ea u32) (n u64)) s64 n)
(defhost host-fs-seek ((h u32) (off s64) (whence u32)) s64 off)
(defhost host-fs-size ((h u32)) s64 0)
(defhost host-fs-stat ((path u32) (len u32)) s64 -1)
(defhost host-fs-mkdir ((path u32) (len u32)) s32 0)
(defhost host-fs-unlink ((path u32) (len u32)) s32 -1)
(defhost host-fs-rmdir ((path u32) (len u32)) s32 -1)
(defhost host-fs-dirent ((path u32) (len u32) (index u32) (name u32) (max u32)) s32 -1)
(defhost host-fs-ftruncate ((h u32) (size u64)) s32 0)

(defconstant +fs-enoent+ -1)
(defconstant +fs-eexist+ -2)
(defconstant +fs-eisdir+ -3)

(defconstant +dev-none+ 0)
(defconstant +dev-cdrom+ 1)
(defconstant +dev-hdd+ 2)

(defconstant +files+ 256)
(defconstant +path-max+ 255)
(defconstant +fpath-base+ (+ +kstr-base+ #x4000))     ; a file's canonical path, 256 bytes each
(defconstant +fmask-base+ (+ +kstr-base+ #x14000))    ; a directory's search mask, 64 bytes each
(defconstant +host-buf+ (+ +kstr-base+ #x18000))      ; a host path, 512 bytes
(defconstant +host-buf2+ (+ +kstr-base+ #x18200))     ; a directory entry's host path
(defconstant +name-buf+ (+ +kstr-base+ #x18400))      ; a directory entry's name

;; file attributes, dispositions, options [NXDK] (winnt.h, the NT ones)
(defconstant +fa-readonly+ 1)
(defconstant +fa-directory+ #x10)
(defconstant +fa-normal+ #x80)
(defconstant +file-supersede+ 0)
(defconstant +file-open+ 1)
(defconstant +file-create+ 2)
(defconstant +file-open-if+ 3)
(defconstant +file-overwrite+ 4)
(defconstant +file-overwrite-if+ 5)
(defconstant +file-directory-file+ 1)
(defconstant +file-non-directory-file+ #x40)
;; the disk's config area: Partition0's bytes before the first partition [XBOXDEVWIKI-HDD]
(defconstant +config-area+ #x80000)

(declaim (type (simple-array u8 (256)) *f-used* *f-dev* *f-dir* *f-part* *f-delete* *f-mask-len* *f-vol*)
         (type (simple-array u32 (256)) *f-lba* *f-size* *f-enum* *f-path-len*)
         (type (simple-array (signed-byte 32) (256)) *f-host*)
         (type (simple-array u64 (256)) *f-pos*)
         (type (simple-array u8 (26)) *drive-len*)
         (type u32 *path-len* *rest* *rest-len* *host-len* *io-said* *io-info*) (type u8 *path-dev* *path-part*))
(defparameter *f-used* (make-array 256 :element-type 'u8 :initial-element 0))
(defparameter *f-dev* (make-array 256 :element-type 'u8 :initial-element 0))
(defparameter *f-dir* (make-array 256 :element-type 'u8 :initial-element 0))
(defparameter *f-part* (make-array 256 :element-type 'u8 :initial-element 0))
(defparameter *f-delete* (make-array 256 :element-type 'u8 :initial-element 0))
(defparameter *f-mask-len* (make-array 256 :element-type 'u8 :initial-element 0))
(defparameter *f-vol* (make-array 256 :element-type 'u8 :initial-element 0))     ; 1: a partition itself
(defparameter *f-lba* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *f-size* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *f-enum* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *f-path-len* (make-array 256 :element-type 'u32 :initial-element 0))
(defparameter *f-host* (make-array 256 :element-type '(signed-byte 32) :initial-element -1))
(defparameter *f-pos* (make-array 256 :element-type 'u64 :initial-element 0))
(defparameter *drive-len* (make-array 26 :element-type 'u8 :initial-element 0))
(defparameter *path-len* 0)       ; the canonical path in +PATH-BUF2+
(defparameter *path-dev* 0)
(defparameter *path-part* 0)
(defparameter *rest* 0)           ; the path on its device: its address and length
(defparameter *rest-len* 0)
(defparameter *host-len* 0)       ; the host path in +HOST-BUF+
(defparameter *io-info* 0)        ; the IO_STATUS_BLOCK's Information of an open
(defparameter *io-said* 0)        ; bit 0: an APC routine; bit 1: a write to the disc; bit 2: past the config area; bit 3: a volume's sectors

(defmacro fpath (i) `(+ +fpath-base+ (* 256 ,i)))

(defun copy-bytes (to from n)
  (declare (type u32 to from n))
  (dotimes (i n) (wr8 (+ to i) (rd8 (+ from i))))
  nil)

(defun io-reset ()
  (dotimes (i +files+)
    (when (and (= (aref *f-used* i) 1) (>= (aref *f-host* i) 0)) (host-fs-close (aref *f-host* i)))
    (setf (aref *f-used* i) 0 (aref *f-host* i) -1))
  (dotimes (k 26) (setf (aref *drive-len* k) 0))
  (setf (aref *drive-len* 3) (put-literal (+ +drive-str+ (* 3 256)) "\\Device\\CdRom0"))
  ;; the hard disk's partitions: host directories, made when missing
  (host-fs-mkdir +host-buf+ (put-literal +host-buf+ "/xbox"))
  (host-fs-mkdir +host-buf+ (put-literal +host-buf+ "/xbox/hdd"))
  (let ((n (put-literal +host-buf+ "/xbox/hdd/partition0")))
    (dotimes (p 5)
      (wr8 (+ +host-buf+ n -1) (+ 49 p))
      (host-fs-mkdir +host-buf+ n))
    ;; partition 0: the config area, a file of zeros when it is missing (a disk the console never wrote);
    ;; an empty directory of an older fs root is removed first
    (wr8 (+ +host-buf+ n -1) 48)
    (when (= (host-fs-stat +host-buf+ n) +fs-eisdir+) (host-fs-rmdir +host-buf+ n))
    (when (< (host-fs-stat +host-buf+ n) +config-area+)
      (let ((h (host-fs-open +host-buf+ n (logior 2 #o100))))
        (declare (type (signed-byte 32) h))
        (if (< h 0)
            (say 0 "kernel: the config area xbox/hdd/partition0 cannot be made below --fs-root; Partition0 is not there")
            (progn (host-fs-ftruncate h +config-area+) (host-fs-close h))))))
  (setq *io-said* 0)
  nil)

;;; ---- names -----------------------------------------------------------------------------------------

(defun prefix-ci-p (a alen lit-ea lit-len)
  "T when the ALEN bytes at A begin with the LIT-LEN bytes at LIT-EA, ASCII case ignored"
  (declare (type u32 a alen lit-ea lit-len))
  (and (>= alen lit-len) (bytes-equal-ci a lit-ea lit-len)))

(defun resolve-device ()
  "the canonical path (+PATH-BUF2+, *PATH-LEN*) to its device: *PATH-DEV*, *PATH-PART*, *REST* -> T, or NIL"
  (let* ((p +path-buf2+) (n *path-len*) (lit (+ +path-buf+ #x380))
         (l1 (put-literal lit "\\Device\\CdRom0")))
    (declare (type u32 p n lit l1))
    (cond ((and (prefix-ci-p p n lit l1) (or (= n l1) (= (rd8 (+ p l1)) 92)))
           (setq *path-dev* +dev-cdrom+ *path-part* 0 *rest* (+ p l1) *rest-len* (- n l1))
           t)
          ((let ((l2 (put-literal lit "\\Device\\Harddisk0\\Partition")))
             (and (prefix-ci-p p n lit l2) (> n l2) (>= (rd8 (+ p l2)) 48) (<= (rd8 (+ p l2)) 53)
                  (or (= n (+ l2 1)) (= (rd8 (+ p l2 1)) 92))
                  (progn (setq *path-dev* +dev-hdd+ *path-part* (- (rd8 (+ p l2)) 48)
                               *rest* (+ p l2 1) *rest-len* (- n l2 1))
                         t))))
          (t (setq *path-dev* +dev-none+) nil))))

(defun resolve-name (root name-ea name-len)
  "the name of NAME-LEN bytes at NAME-EA, relative to the handle ROOT (0: none) -> T with the device and
   path set (resolve-device), or NIL when no device has it"
  (declare (type u32 root name-ea name-len))
  (let ((n 0) (src name-ea) (len (min name-len 900)))
    (declare (type u32 n src len))
    ;; the root's path first
    (unless (= root 0)
      (let ((s (handle-slot root)))
        (declare (type (signed-byte 32) s))
        (when (and (>= s 0) (= (aref *h-kind* s) +h-file+))
          (let ((f (aref *h-aux* s)))
            (setq n (aref *f-path-len* f))
            (copy-bytes +path-buf+ (fpath f) n)
            (when (and (> len 0) (/= (rd8 src) 92) (> n 0) (/= (rd8 (+ +path-buf+ n -1)) 92))
              (wr8 (+ +path-buf+ n) 92) (setq n (+ n 1)))))))
    (copy-bytes (+ +path-buf+ n) src len)
    (setq n (+ n len))
    ;; "\??\" and a drive letter
    (let ((p +path-buf+))
      (declare (type u32 p))
      (when (and (>= n 4) (= (rd8 p) 92) (= (rd8 (+ p 1)) 63) (= (rd8 (+ p 2)) 63) (= (rd8 (+ p 3)) 92))
        (setq p (+ p 4) n (- n 4)))
      (if (and (>= n 2) (= (rd8 (+ p 1)) 58) (>= (upcase8 (rd8 p)) 65) (<= (upcase8 (rd8 p)) 90))
          (let* ((k (- (upcase8 (rd8 p)) 65)) (tl (aref *drive-len* k)))
            (declare (type u32 k tl))
            (when (= tl 0) (return-from resolve-name nil))
            (copy-bytes +path-buf2+ (+ +drive-str+ (* 256 k)) tl)
            (copy-bytes (+ +path-buf2+ tl) (+ p 2) (- n 2))
            (setq *path-len* (+ tl (- n 2))))
          (progn (copy-bytes +path-buf2+ p n) (setq *path-len* n))))
    ;; no trailing separator, but the device's own name
    (loop while (and (> *path-len* 1) (= (rd8 (+ +path-buf2+ *path-len* -1)) 92)) do
      (setq *path-len* (- *path-len* 1)))
    (resolve-device)))

(defun host-path ()
  "the hard disk path (*PATH-PART*, *REST*) as a host path in +HOST-BUF+, lower case, '/' separated"
  (let ((n (put-literal +host-buf+ "/xbox/hdd/partition0")))
    (declare (type u32 n))
    (wr8 (+ +host-buf+ n -1) (+ 48 *path-part*))
    (dotimes (i (min *rest-len* 400))
      (let ((c (rd8 (+ *rest* i))))
        (wr8 (+ +host-buf+ n) (cond ((= c 92) 47) ((and (>= c 65) (<= c 90)) (+ c 32)) (t c)))
        (setq n (+ n 1))))
    (setq *host-len* n))
  nil)

;;; ---- files ---------------------------------------------------------------------------------------------

(defun file-new ()
  "a free file record, its path the canonical path -> its index, or -1"
  (dotimes (i +files+ -1)
    (when (= (aref *f-used* i) 0)
      (setf (aref *f-used* i) 1 (aref *f-host* i) -1 (aref *f-pos* i) 0 (aref *f-enum* i) 0 (aref *f-delete* i) 0
            (aref *f-mask-len* i) 0 (aref *f-vol* i) 0 (aref *f-dev* i) *path-dev* (aref *f-part* i) *path-part*
            (aref *f-path-len* i) (min *path-len* +path-max+))
      (copy-bytes (fpath i) +path-buf2+ (aref *f-path-len* i))
      (return i))))

(defun io-close (f)
  "file record F closed: its host file closed, deleted when that was asked"
  (declare (type u32 f))
  (when (= (aref *f-used* f) 1)
    (when (>= (aref *f-host* f) 0) (host-fs-close (aref *f-host* f)))
    (when (= (aref *f-delete* f) 1)
      (setq *path-len* (aref *f-path-len* f))
      (copy-bytes +path-buf2+ (fpath f) *path-len*)
      (when (resolve-device)
        (host-path)
        (if (= (aref *f-dir* f) 1) (host-fs-rmdir +host-buf+ *host-len*) (host-fs-unlink +host-buf+ *host-len*))))
    (setf (aref *f-used* f) 0 (aref *f-host* f) -1))
  nil)

(defun iosb (p status info)
  (declare (type u32 p status info))
  (unless (= p 0) (wr32 p status) (wr32 (+ p 4) info))
  status)

(defun file-handle (f)
  "a handle to file record F, its body a signaled notification event -> the handle, or 0"
  (declare (type u32 f))
  (let ((o (obj-alloc)))
    (declare (type u32 o))
    (if (= o 0)
        0
        (progn (wr8 o +ko-event-notification+) (wr8 (+ o 2) 4) (wr32 (+ o 4) 1)
               (wr32 (+ o 8) (+ o 8)) (wr32 (+ o 12) (+ o 8))
               (let ((h (handle-new +h-file+ o f))) (when (= h 0) (obj-free o)) h)))))

(defun file-of (h)
  "the file record of handle H, or -1"
  (declare (type u32 h))
  (let ((s (handle-slot h)))
    (declare (type (signed-byte 32) s))
    (if (and (>= s 0) (= (aref *h-kind* s) +h-file+)) (aref *h-aux* s) -1)))

(defun open-cdrom (f disp options)
  "file record F on the disc -> the status; *IO-INFO* the IO_STATUS Information"
  (declare (type u32 f disp options))
  (let ((r (xdvd-lookup (if (and (> *rest-len* 0) (= (rd8 *rest*) 92)) (+ *rest* 1) *rest*)
                        (if (and (> *rest-len* 0) (= (rd8 *rest*) 92)) (- *rest-len* 1) *rest-len*))))
    (cond ((/= r 0) (if (or (= disp +file-open+) (= disp +file-overwrite+))
                        +status-object-name-not-found+
                        +status-access-denied+))
          ((or (= disp +file-create+)) +status-object-name-collision+)
          ((or (= disp +file-supersede+) (= disp +file-overwrite+) (= disp +file-overwrite-if+)) +status-access-denied+)
          (t (let ((dir (if (logtest *xdvd-file-attr* +fa-directory+) 1 0)))
               (cond ((and (= dir 1) (logtest options +file-non-directory-file+)) +status-file-is-a-directory+)
                     ((and (= dir 0) (logtest options +file-directory-file+)) +status-not-a-directory+)
                     (t (setq *io-info* 1)
                        (setf (aref *f-lba* f) *xdvd-file-lba* (aref *f-size* f) *xdvd-file-size* (aref *f-dir* f) dir)
                        +ok+)))))))

(defun open-hdd (f disp options)
  "file record F on the hard disk -> the status; *IO-INFO* the IO_STATUS Information"
  (declare (type u32 f disp options))
  (host-path)
  ;; Partition0 is the disk itself: no names below it *(unverified: the status)*
  (when (and (= *path-part* 0) (> *rest-len* 0)) (return-from open-hdd +status-object-path-not-found+))
  (when (= *rest-len* 0) (setf (aref *f-vol* f) 1))
  (let* ((st (host-fs-stat +host-buf+ *host-len*)) (exists (/= st +fs-enoent+)) (dir (= st +fs-eisdir+)))
    (declare (type (signed-byte 64) st))
    (setf (aref *f-size* f) (if (>= st 0) st 0))
    (cond ((and exists (= disp +file-create+)) +status-object-name-collision+)
          ((and (not exists) (or (= disp +file-open+) (= disp +file-overwrite+))) +status-object-name-not-found+)
          ((and dir (logtest options +file-non-directory-file+)) +status-file-is-a-directory+)
          ((and exists (not dir) (logtest options +file-directory-file+)) +status-not-a-directory+)
          ((or dir (and (not exists) (logtest options +file-directory-file+)))
           (if (and (not exists) (< (host-fs-mkdir +host-buf+ *host-len*) 0))
               +status-object-path-not-found+
               (progn (setf (aref *f-dir* f) 1) (setq *io-info* (if exists 1 2)) +ok+)))
          (t
           (let* ((trunc (and exists (or (= disp +file-supersede+) (= disp +file-overwrite+) (= disp +file-overwrite-if+))))
                  (h (host-fs-open +host-buf+ *host-len* (logior 2 (if exists 0 #o100) (if trunc #o1000 0)))))
             (declare (type (signed-byte 32) h))
             (if (< h 0)
                 (if (= h +fs-enoent+) +status-object-path-not-found+ +status-access-denied+)
                 (progn (setf (aref *f-host* f) h (aref *f-dir* f) 0 (aref *f-size* f) (if trunc 0 (aref *f-size* f)))
                        (setq *io-info* (if exists (if trunc 3 1) 2))
                        +ok+)))))))

(defun file-open (out oa iosb-p disp options)
  "NtCreateFile's and NtOpenFile's work -> the status"
  (declare (type u32 out oa iosb-p disp options))
  (let ((str (rd32 (+ oa 4))))
    (unless (= str 0) (say 3 "kernel:   the name " (text (rd32 (+ str 4)) (min 200 (rd16 str)))))
    (if (or (= str 0) (not (resolve-name (rd32 oa) (rd32 (+ str 4)) (rd16 str))))
        (iosb iosb-p +status-object-path-not-found+ 0)
        (let ((f (file-new)))
          (declare (type (signed-byte 32) f))
          (if (< f 0)
              (iosb iosb-p +status-insufficient-resources+ 0)
              (let ((r (if (= *path-dev* +dev-cdrom+) (open-cdrom f disp options) (open-hdd f disp options))))
                (declare (type u32 r))
                (if (/= r +ok+)
                    (progn (setf (aref *f-used* f) 0) (iosb iosb-p r 0))
                    (let ((h (file-handle f)))
                      (if (= h 0)
                          (progn (io-close f) (iosb iosb-p +status-insufficient-resources+ 0))
                          (progn (wr32 out h) (iosb iosb-p +ok+ *io-info*)))))))))))

;; NtCreateFile(FileHandle*, DesiredAccess, ObjectAttributes*, IoStatusBlock*, AllocationSize*, FileAttributes,
;; ShareAccess, CreateDisposition, CreateOptions)
(defkernel "NtCreateFile" (out access oa iosb-p alloc attrs share disp options)
  (file-open out oa iosb-p disp options))

;; NtOpenFile(FileHandle*, DesiredAccess, ObjectAttributes*, IoStatusBlock*, ShareAccess, OpenOptions)
(defkernel "NtOpenFile" (out access oa iosb-p share options)
  (file-open out oa iosb-p +file-open+ options))

(defun io-done (event apc)
  (declare (type u32 event apc))
  (unless (= event 0)
    (let ((o (handle-object event))) (unless (= o 0) (wr32 (+ o 4) 1) (wake-check))))
  (when (and (/= apc 0) (not (logtest *io-said* 1)))
    (setq *io-said* (logior *io-said* 1))
    (say 0 "kernel: an I/O call gave an APC routine (" (hex apc 8) "); APCs are not described yet, it is not called"))
  nil)

(defun io-offset (f offp)
  "the byte offset of a read or write: *OFFP, or the file's position when OFFP is 0 or names it"
  (declare (type u32 f offp))
  (if (or (= offp 0) (and (= (rd32 (+ offp 4)) #xFFFFFFFF) (= (rd32 offp) #xFFFFFFFE)))
      (aref *f-pos* f)
      (rd64 offp)))

(defun volume-sectors (f buf len write)
  "a read (WRITE 0: zeros at BUF) or a write (dropped) of LEN bytes of partition F's sectors -> LEN; said
   one time"
  (declare (type u32 f buf len) (type u8 write))
  (unless (logtest *io-said* 8)
    (setq *io-said* (logior *io-said* 8))
    (say 0 "kernel: the sectors of Partition" (udec (aref *f-part* f)) " are not described (its file system is "
         "a host directory): reads give zeros, writes are dropped"))
  (when (= write 0) (mem-zero buf len))
  len)

(defun past-config-p (f off len)
  "T when a read or write of LEN bytes at OFF on file record F goes past Partition0's config area: said
   one time; the partitions' bytes are host directories here, not a disk image"
  (declare (type u32 f len) (type u64 off))
  (when (and (= (aref *f-dev* f) +dev-hdd+) (= (aref *f-part* f) 0) (> (+ off len) +config-area+))
    (unless (logtest *io-said* 4)
      (setq *io-said* (logior *io-said* 4))
      (say 0 "kernel: refused: an access of Partition0 at " (hex (wrap 32 off) 8) " goes past the config area; "
           "the partitions are host directories, their sectors are not described"))
    t))

;; NtReadFile(FileHandle, Event, ApcRoutine, ApcContext, IoStatusBlock*, Buffer, Length, ByteOffset*)
(defkernel "NtReadFile" (h event apc apc-ctx iosb-p buf len offp)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (if (< f 0)
        +status-invalid-handle+
        (let* ((off (io-offset f offp))
               (n (cond ((and (= (aref *f-vol* f) 1) (= (aref *f-dir* f) 1)) (volume-sectors f buf len 0))
                        ((= (aref *f-dir* f) 1) -1)
                        ((past-config-p f off len) -1)
                        ((= (aref *f-dev* f) +dev-cdrom+)
                         (if (>= off (aref *f-size* f)) 0 (xdvd-read (aref *f-lba* f) (aref *f-size* f) off len buf)))
                        (t (if (< (host-fs-seek (aref *f-host* f) off 0) 0) -1 (host-fs-read (aref *f-host* f) buf len))))))
          (declare (type u64 off) (type (signed-byte 64) n))
          (prog1
              (cond ((< n 0) (iosb iosb-p (if (= (aref *f-dir* f) 1) +status-invalid-device-request+ +status-unsuccessful+) 0))
                    ((and (= n 0) (> len 0)) (iosb iosb-p +status-end-of-file+ 0))
                    (t (setf (aref *f-pos* f) (+ off n)) (iosb iosb-p +ok+ n)))
            (io-done event apc))))))

;; NtWriteFile(FileHandle, Event, ApcRoutine, ApcContext, IoStatusBlock*, Buffer, Length, ByteOffset*)
(defkernel "NtWriteFile" (h event apc apc-ctx iosb-p buf len offp)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (if (< f 0)
        +status-invalid-handle+
        (prog1
            (cond
              ((and (= (aref *f-vol* f) 1) (= (aref *f-dir* f) 1))
               (let ((off (io-offset f offp)))
                 (declare (type u64 off))
                 (volume-sectors f buf len 1)
                 (setf (aref *f-pos* f) (+ off len))
                 (iosb iosb-p +ok+ len)))
              ((or (/= (aref *f-dev* f) +dev-hdd+) (< (aref *f-host* f) 0))
                (iosb iosb-p +status-access-denied+ 0))
              (t
                (let* ((off (io-offset f offp))
                       (n (if (or (past-config-p f off len) (< (host-fs-seek (aref *f-host* f) off 0) 0)) -1 (host-fs-write (aref *f-host* f) buf len))))
                  (declare (type u64 off) (type (signed-byte 64) n))
                  (if (< n 0)
                      (iosb iosb-p +status-unsuccessful+ 0)
                      (progn (setf (aref *f-pos* f) (+ off n) (aref *f-size* f) (max (aref *f-size* f) (+ off n)))
                             (iosb iosb-p +ok+ n))))))
          (io-done event apc)))))

(defkernel "NtFlushBuffersFile" (h iosb-p)
  (if (< (file-of h) 0) +status-invalid-handle+ (iosb iosb-p +ok+ 0)))

(defun file-attrs (dir dev)
  (declare (type u32 dir dev))
  (logior (if (= dir 1) +fa-directory+ 0) (if (= dev +dev-cdrom+) +fa-readonly+ 0) (if (= dir 1) 0 +fa-normal+)))

(defun put-times (a)
  "four times at A (creation, last access, last write, change): the system time's start, a fixed date"
  (declare (type u32 a))
  (dotimes (k 4) (wr64 (+ a (* 8 k)) +systime-base+))
  nil)

(defun file-current-size (f)
  (declare (type u32 f))
  (if (>= (aref *f-host* f) 0)
      (let ((s (host-fs-size (aref *f-host* f)))) (if (< s 0) 0 s))
      (aref *f-size* f)))

(defun say-class (class)
  (declare (type u32 class))
  (say 0 "information class " (udec class) " is not described yet"))

;; NtQueryInformationFile(FileHandle, IoStatusBlock*, FileInformation, Length, FileInformationClass)
(defkernel "NtQueryInformationFile" (h iosb-p info len class)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (if (< f 0)
        +status-invalid-handle+
        (let ((size (file-current-size f)) (dir (aref *f-dir* f)))
          (declare (type u64 size))
          (case class
            ;; FileBasicInformation: four times, the attributes
            (4 (if (< len 40) (iosb iosb-p +status-buffer-too-small+ 0)
                   (progn (put-times info) (wr32 (+ info 32) (file-attrs dir (aref *f-dev* f))) (wr32 (+ info 36) 0)
                          (iosb iosb-p +ok+ 40))))
            ;; FileStandardInformation: AllocationSize, EndOfFile, NumberOfLinks, DeletePending, Directory
            (5 (if (< len 24) (iosb iosb-p +status-buffer-too-small+ 0)
                   (progn (wr64 info (* 4096 (ceiling size 4096))) (wr64 (+ info 8) size) (wr32 (+ info 16) 1)
                          (wr8 (+ info 20) (aref *f-delete* f)) (wr8 (+ info 21) dir) (wr16 (+ info 22) 0)
                          (iosb iosb-p +ok+ 24))))
            ;; FilePositionInformation
            (14 (if (< len 8) (iosb iosb-p +status-buffer-too-small+ 0)
                    (progn (wr64 info (aref *f-pos* f)) (iosb iosb-p +ok+ 8))))
            ;; FileNetworkOpenInformation: four times, AllocationSize, EndOfFile, the attributes
            (34 (if (< len 56) (iosb iosb-p +status-buffer-too-small+ 0)
                    (progn (put-times info) (wr64 (+ info 32) (* 4096 (ceiling size 4096))) (wr64 (+ info 40) size)
                           (wr32 (+ info 48) (file-attrs dir (aref *f-dev* f))) (wr32 (+ info 52) 0)
                           (iosb iosb-p +ok+ 56))))
            (otherwise
             (host-write-string "kernel: NtQueryInformationFile: ") (say-class class)
             (iosb iosb-p +status-invalid-info-class+ 0)))))))

;; NtSetInformationFile(FileHandle, IoStatusBlock*, FileInformation, Length, FileInformationClass)
(defkernel "NtSetInformationFile" (h iosb-p info len class)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (if (< f 0)
        +status-invalid-handle+
        (case class
          ;; FileBasicInformation (the times and attributes: not kept), FileAllocationInformation (no
          ;; preallocation on the host)
          ((4 19) (iosb iosb-p +ok+ 0))
          ;; FileDispositionInformation: DeleteFile, done at the close
          (13 (if (/= (aref *f-dev* f) +dev-hdd+)
                  (iosb iosb-p +status-access-denied+ 0)
                  (progn (setf (aref *f-delete* f) (if (= (rd8 info) 0) 0 1)) (iosb iosb-p +ok+ 0))))
          ;; FilePositionInformation
          (14 (setf (aref *f-pos* f) (rd64 info)) (iosb iosb-p +ok+ 0))
          ;; FileEndOfFileInformation
          (20 (if (< (aref *f-host* f) 0)
                  (iosb iosb-p +status-access-denied+ 0)
                  (progn (host-fs-ftruncate (aref *f-host* f) (rd64 info)) (setf (aref *f-size* f) (rd64 info))
                         (iosb iosb-p +ok+ 0))))
          (otherwise
           (host-write-string "kernel: NtSetInformationFile: ") (say-class class)
           (iosb iosb-p +status-invalid-info-class+ 0))))))

;; NtQueryVolumeInformationFile(FileHandle, IoStatusBlock*, FsInformation, Length, FsInformationClass). The
;; hard disk's partitions report 4 GiB free of 4 GiB, in 16 KiB clusters of 512-byte sectors *(unverified:
;; the retail disk's cluster size)*; the disc its image's sectors, none free
(defkernel "NtQueryVolumeInformationFile" (h iosb-p info len class)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (if (< f 0)
        +status-invalid-handle+
        (let* ((cd (= (aref *f-dev* f) +dev-cdrom+)) (spu (if cd 1 32)) (bps (if cd 2048 512))
               (total (if cd #x3A2D80 #x40000)) (free (if cd 0 #x40000)))
          (declare (type u32 spu bps total free))
          (case class
            ;; FileFsSizeInformation
            (3 (if (< len 24) (iosb iosb-p +status-buffer-too-small+ 0)
                   (progn (wr64 info total) (wr64 (+ info 8) free) (wr32 (+ info 16) spu) (wr32 (+ info 20) bps)
                          (iosb iosb-p +ok+ 24))))
            ;; FileFsDeviceInformation: DeviceType (FILE_DEVICE_CD_ROM_FILE_SYSTEM 3, FILE_DEVICE_DISK_FILE_SYSTEM 8)
            (4 (if (< len 8) (iosb iosb-p +status-buffer-too-small+ 0)
                   (progn (wr32 info (if cd 3 8)) (wr32 (+ info 4) (if cd 1 0)) (iosb iosb-p +ok+ 8))))
            ;; FileFsFullSizeInformation
            (7 (if (< len 32) (iosb iosb-p +status-buffer-too-small+ 0)
                   (progn (wr64 info total) (wr64 (+ info 8) free) (wr64 (+ info 16) free) (wr32 (+ info 24) spu)
                          (wr32 (+ info 28) bps) (iosb iosb-p +ok+ 32))))
            (otherwise
             (host-write-string "kernel: NtQueryVolumeInformationFile: ") (say-class class)
             (iosb iosb-p +status-invalid-info-class+ 0)))))))

;;; ---- a volume's controls -----------------------------------------------------------------------------------
;;; The retail disk [XBOXDEVWIKI-HDD]: its partitions' bytes (the start, the length) by number; Partition0
;;; is the whole disk, from 0 to the end of Partition1 (1DDD80000h bytes, 8 GB). The geometry is the disk's
;;; sectors as cylinders of one track of one sector of 512 bytes *(unverified: the kernel's own values)*.

(defconstant +disk-bytes+ #x1DDD80000)

(defun part-start (n)
  (declare (type u32 n))
  (case n (1 #xABE80000) (2 #x8CA80000) (3 #x80000) (4 #x2EE80000) (5 #x5DC80000) (otherwise 0)))

(defun part-length (n)
  (declare (type u32 n))
  (case n (1 #x131F00000) (2 #x1F400000) ((3 4 5) #x2EE00000) (otherwise +disk-bytes+)))

(defconstant +ioctl-disk-get-drive-geometry+ #x70000)     ; [NXDK] xboxkrnl.h, CTL_CODE(7, 0, 0, 0)
(defconstant +ioctl-disk-get-partition-info+ #x74004)     ; CTL_CODE(7, 1, 0, 1)
(defconstant +fsctl-dismount-volume+ #x90020)             ; CTL_CODE(9, 8, 0, 0)

;; NtDeviceIoControlFile(FileHandle, Event, ApcRoutine, ApcContext, IoStatusBlock*, IoControlCode, InputBuffer,
;; InputBufferLength, OutputBuffer, OutputBufferLength): the disk's two controls on a partition opened
;; itself; another control, or another file, is refused by name with STATUS_INVALID_DEVICE_REQUEST
(defkernel "NtDeviceIoControlFile" (h event apc apc-ctx iosb-p code in in-len out out-len)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (cond
      ((< f 0) +status-invalid-handle+)
      ((/= (aref *f-vol* f) 1)
       (say 0 "kernel: NtDeviceIoControlFile: control " (hex code 8) " on a file that is no partition is not described yet")
       (iosb iosb-p +status-invalid-device-request+ 0))
      ((= code +ioctl-disk-get-drive-geometry+)
       (if (< out-len 24)
           (iosb iosb-p +status-buffer-too-small+ 0)
           ;; DISK_GEOMETRY: Cylinders, MediaType FixedMedia (12), TracksPerCylinder, SectorsPerTrack, BytesPerSector
           (progn (wr64 out (floor +disk-bytes+ 512)) (wr32 (+ out 8) 12) (wr32 (+ out 12) 1) (wr32 (+ out 16) 1)
                  (wr32 (+ out 20) 512)
                  (prog1 (iosb iosb-p +ok+ 24) (io-done event apc)))))
      ((= code +ioctl-disk-get-partition-info+)
       (if (< out-len 32)
           (iosb iosb-p +status-buffer-too-small+ 0)
           ;; PARTITION_INFORMATION: StartingOffset, PartitionLength, HiddenSectors, PartitionNumber,
           ;; PartitionType, BootIndicator, RecognizedPartition, RewritePartition *(unverified: the hidden
           ;; sectors 0, the type 0)*
           (let ((n (aref *f-part* f)))
             (wr64 out (part-start n)) (wr64 (+ out 8) (part-length n)) (wr32 (+ out 16) 0) (wr32 (+ out 20) n)
             (wr8 (+ out 24) 0) (wr8 (+ out 25) 0) (wr8 (+ out 26) 1) (wr8 (+ out 27) 0)
             (prog1 (iosb iosb-p +ok+ 32) (io-done event apc)))))
      (t (say 0 "kernel: NtDeviceIoControlFile: control " (hex code 8) " is not described yet")
         (iosb iosb-p +status-invalid-device-request+ 0)))))

;; NtFsControlFile(FileHandle, Event, ApcRoutine, ApcContext, IoStatusBlock*, FsControlCode, InputBuffer,
;; InputBufferLength, OutputBuffer, OutputBufferLength): FSCTL_DISMOUNT_VOLUME on a partition: the host
;; directory has no mount state, so it is done at once; another code is refused by name
(defkernel "NtFsControlFile" (h event apc apc-ctx iosb-p code in in-len out out-len)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (cond
      ((< f 0) +status-invalid-handle+)
      ((and (= code +fsctl-dismount-volume+) (= (aref *f-vol* f) 1))
       (prog1 (iosb iosb-p +ok+ 0) (io-done event apc)))
      (t (say 0 "kernel: NtFsControlFile: control " (hex code 8) " is not described yet")
         (iosb iosb-p +status-invalid-device-request+ 0)))))

;;; ---- directories -----------------------------------------------------------------------------------------

(defun mask-match (m mlen s slen)
  "T when the SLEN bytes at S match the mask of MLEN bytes at M ('*' any run, '?' one byte), case ignored"
  (declare (type u32 m mlen s slen))
  (let ((i 0) (j 0) (star -1) (mark 0))
    (declare (type u32 i j mark) (type (signed-byte 32) star))
    (loop while (< j slen) do
      (cond ((and (< i mlen) (or (= (rd8 (+ m i)) 63) (= (upcase8 (rd8 (+ m i))) (upcase8 (rd8 (+ s j))))))
             (setq i (+ i 1) j (+ j 1)))
            ((and (< i mlen) (= (rd8 (+ m i)) 42)) (setq star i mark j i (+ i 1)))
            ((>= star 0) (setq i (+ star 1) mark (+ mark 1) j mark))
            (t (return-from mask-match nil))))
    (loop while (and (< i mlen) (= (rd8 (+ m i)) 42)) do (setq i (+ i 1)))
    (= i mlen)))

(defun dir-next (f)
  "the next entry of directory F matching its mask -> T with its name at +NAME-BUF+ (*REST-LEN* bytes), its
   size in *XDVD-FILE-SIZE* and its directory bit in *XDVD-FILE-ATTR*, or NIL at the end"
  (declare (type u32 f))
  (loop
    (let ((k (aref *f-enum* f)))
      (setf (aref *f-enum* f) (+ k 1))
      (if (= (aref *f-dev* f) +dev-cdrom+)
          (progn
            (unless (= (xdvd-entry (aref *f-lba* f) (aref *f-size* f) k) 0) (return nil))
            (setq *rest-len* *xdvd-name-len*)
            (copy-bytes +name-buf+ *xdvd-name* *xdvd-name-len*))
          (let ((r (progn (setq *path-len* (aref *f-path-len* f)) (copy-bytes +path-buf2+ (fpath f) *path-len*)
                          (resolve-device) (host-path)
                          (host-fs-dirent +host-buf+ *host-len* k +name-buf+ 200))))
            (declare (type (signed-byte 32) r))
            (when (< r 0) (return nil))
            (setq *rest-len* (logand r #xFFFF) *xdvd-file-attr* (if (logtest r #x10000) +fa-directory+ 0))
            (copy-bytes +host-buf2+ +host-buf+ *host-len*)
            (wr8 (+ +host-buf2+ *host-len*) 47)
            (copy-bytes (+ +host-buf2+ *host-len* 1) +name-buf+ *rest-len*)
            (let ((s (host-fs-stat +host-buf2+ (+ *host-len* 1 *rest-len*))))
              (setq *xdvd-file-size* (if (> s 0) s 0)))))
      (when (or (= (aref *f-mask-len* f) 0)
                (mask-match (+ +fmask-base+ (* 64 f)) (aref *f-mask-len* f) +name-buf+ *rest-len*))
        (return t)))))

;; NtQueryDirectoryFile(FileHandle, Event, ApcRoutine, ApcContext, IoStatusBlock*, FileInformation, Length,
;; FileInformationClass, FileMask (PANSI_STRING), RestartScan): one entry a call, the class
;; FileDirectoryInformation (1) with its name in ANSI [NXDK]
(defkernel "NtQueryDirectoryFile" (h event apc apc-ctx iosb-p info len class mask restart)
  (let ((f (file-of h)))
    (declare (type (signed-byte 32) f))
    (cond ((< f 0) +status-invalid-handle+)
          ((= (aref *f-dir* f) 0) (iosb iosb-p +status-invalid-parameter+ 0))
          ((/= class 1)
           (host-write-string "kernel: NtQueryDirectoryFile: ") (say-class class)
           (iosb iosb-p +status-invalid-info-class+ 0))
          (t
           (when (or (/= restart 0) (and (/= mask 0) (= (aref *f-enum* f) 0)))
             (setf (aref *f-enum* f) 0)
             (let ((ml (if (= mask 0) 0 (min 63 (rd16 mask)))))
               (setf (aref *f-mask-len* f) ml)
               (unless (= ml 0) (copy-bytes (+ +fmask-base+ (* 64 f)) (rd32 (+ mask 4)) ml))
               ;; "*" and "*.*" match every name
               (when (or (and (= ml 1) (= (rd8 (+ +fmask-base+ (* 64 f))) 42))
                         (and (= ml 3) (bytes= (+ +fmask-base+ (* 64 f)) "*.*")))
                 (setf (aref *f-mask-len* f) 0))))
           (prog1
               (if (not (dir-next f))
                   (iosb iosb-p (if (= (aref *f-enum* f) 1) +status-object-name-not-found+ +status-no-more-files+) 0)
                   (let ((need (+ #x40 *rest-len*)))
                     (if (< len need)
                         (progn (setf (aref *f-enum* f) (- (aref *f-enum* f) 1)) (iosb iosb-p +status-buffer-overflow+ 0))
                         (progn
                           (mem-zero info #x40)
                           (wr32 (+ info 4) (- (aref *f-enum* f) 1))
                           (put-times (+ info 8))
                           (wr64 (+ info #x28) *xdvd-file-size*)
                           (wr64 (+ info #x30) (* 4096 (ceiling *xdvd-file-size* 4096)))
                           (wr32 (+ info #x38) (file-attrs (if (logtest *xdvd-file-attr* +fa-directory+) 1 0) (aref *f-dev* f)))
                           (wr32 (+ info #x3C) *rest-len*)
                           (copy-bytes (+ info #x40) +name-buf+ *rest-len*)
                           (iosb iosb-p +ok+ need)))))
             (io-done event apc))))))

;; NtQueryFullAttributesFile(ObjectAttributes*, FILE_NETWORK_OPEN_INFORMATION*)
(defkernel "NtQueryFullAttributesFile" (oa info)
  (let ((str (rd32 (+ oa 4))))
    (if (or (= str 0) (not (resolve-name (rd32 oa) (rd32 (+ str 4)) (rd16 str))))
        +status-object-path-not-found+
        (let ((size 0) (dir 0) (found nil))
          (declare (type u64 size) (type u32 dir))
          (if (= *path-dev* +dev-cdrom+)
              (let ((skip (if (and (> *rest-len* 0) (= (rd8 *rest*) 92)) 1 0)))
                (when (= (xdvd-lookup (+ *rest* skip) (- *rest-len* skip)) 0)
                  (setq found t size *xdvd-file-size* dir (if (logtest *xdvd-file-attr* +fa-directory+) 1 0))))
              (progn (host-path)
                     (let ((s (host-fs-stat +host-buf+ *host-len*)))
                       (cond ((= s +fs-eisdir+) (setq found t dir 1))
                             ((>= s 0) (setq found t size s))))))
          (if (not found)
              +status-object-name-not-found+
              (progn (put-times info) (wr64 (+ info 32) (* 4096 (ceiling size 4096))) (wr64 (+ info 40) size)
                     (wr32 (+ info 48) (file-attrs dir *path-dev*)) (wr32 (+ info 52) 0)
                     +ok+))))))

;;; ---- the drive letters: symbolic links "\??\X:" --------------------------------------------------------

(defun link-letter (str)
  "the drive letter's index (0 .. 25) a link name (a PANSI_STRING) names, or -1"
  (declare (type u32 str))
  (let ((n (rd16 str)) (p (rd32 (+ str 4))))
    (declare (type u32 n p))
    (when (and (>= n 4) (= (rd8 p) 92) (= (rd8 (+ p 1)) 63) (= (rd8 (+ p 2)) 63) (= (rd8 (+ p 3)) 92))
      (setq p (+ p 4) n (- n 4)))
    (if (and (= n 2) (= (rd8 (+ p 1)) 58) (>= (upcase8 (rd8 p)) 65) (<= (upcase8 (rd8 p)) 90))
        (- (upcase8 (rd8 p)) 65)
        -1)))

;; IoCreateSymbolicLink(SymbolicLinkName, DeviceName): both PANSI_STRING
(defkernel "IoCreateSymbolicLink" (name target)
  (let ((k (link-letter name)))
    (declare (type (signed-byte 32) k))
    (cond ((< k 0)
           (say 0 "kernel: IoCreateSymbolicLink: a link that is no drive letter is not described yet")
           +status-invalid-parameter+)
          ((/= (aref *drive-len* k) 0) +status-object-name-collision+)
          (t (let ((n (min 255 (rd16 target))))
               (copy-bytes (+ +drive-str+ (* 256 k)) (rd32 (+ target 4)) n)
               (setf (aref *drive-len* k) n)
               (say 1 "kernel: drive " (text (+ (rd32 (+ name 4)) (- (rd16 name) 2)) 2) " is "
                    (text (+ +drive-str+ (* 256 k)) n))
               +ok+)))))

(defkernel "IoDeleteSymbolicLink" (name)
  (let ((k (link-letter name)))
    (declare (type (signed-byte 32) k))
    (if (or (< k 0) (= (aref *drive-len* k) 0))
        +status-object-name-not-found+
        (progn (setf (aref *drive-len* k) 0) +ok+))))

;; NtOpenSymbolicLinkObject(LinkHandle*, ObjectAttributes*)
(defkernel "NtOpenSymbolicLinkObject" (out oa)
  (let* ((str (rd32 (+ oa 4))) (k (if (= str 0) -1 (link-letter str))))
    (declare (type (signed-byte 32) k))
    (if (or (< k 0) (= (aref *drive-len* k) 0))
        +status-object-name-not-found+
        (let ((h (handle-new +h-link+ 0 k)))
          (if (= h 0) +status-insufficient-resources+ (progn (wr32 out h) +ok+))))))

;; NtQuerySymbolicLinkObject(LinkHandle, LinkTarget (PANSI_STRING), ReturnedLength*)
(defkernel "NtQuerySymbolicLinkObject" (h target out-len)
  (let ((s (handle-slot h)))
    (declare (type (signed-byte 32) s))
    (if (or (< s 0) (/= (aref *h-kind* s) +h-link+))
        +status-invalid-handle+
        (let* ((k (aref *h-aux* s)) (n (aref *drive-len* k)) (room (rd16 (+ target 2))))
          (unless (= out-len 0) (wr32 out-len n))
          (if (> n room)
              +status-buffer-too-small+
              (progn (copy-bytes (rd32 (+ target 4)) (+ +drive-str+ (* 256 k)) n)
                     (wr16 target n)
                     +ok+))))))
