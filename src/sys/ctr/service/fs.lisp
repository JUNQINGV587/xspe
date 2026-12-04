;;;; fs.lisp - fs:USER: archives, files and directories: the RomFS where it lies in the image, the SD card and save data on the host.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; After ScarletNX's src/3ds/services/fs.c and file.c ([SCARLETNX]; the
;;;; wire forms are libctru's fs.c, 3DBrew's "Filesystem services") (unverified).
;;;; An archive is opened by its ID and a path; a file or a directory is a
;;;; session of its own (its object's B: 1 + its slot below). The archives:
;;;;
;;;;   3 SelfNCCH  the application's own content: path type 0, the RomFS (its
;;;;               level 3, read where it lies in the image: loader/ncch.lisp)
;;;;   4 SaveData  the application's save data: /3ds/save/<title ID>/ below the
;;;;               host's KIT_FS_ROOT, made when it is first opened (it is then
;;;;               never "not formatted")
;;;;   6, 7 ExtSaveData: /3ds/extdata/<its ID>/
;;;;   9 SDMC      the SD card: /3ds/sdmc/
;;;;
;;;; A path is binary (1, 2), ASCII (3) or UTF-16 (4), whose characters past
;;;; ASCII become ?. The FS's results: 0xC8804478 not found, 0xC82044BE it
;;;; exists, 0xE0E046BE a path the kit does not take.

(in-package :sys.ctr.hle)

;; the platform's guest file system, below KIT_FS_ROOT (the unix resolute; src/sys/ps3/lv2/hosts.lisp
;; declares them with their reference implementations, declared again here as each machine does)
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

(defctr-interface "xspe::ctr::dir" :services () :commands ())

(defconstant +fs-not-found+ #xC8804478)
(defconstant +fs-exists+ #xC82044BE)
(defconstant +fs-bad-path+ #xE0E046BE)
(defconstant +fs-dirent-dir+ #x10000)

(defconstant +fs-slots+ 32)
(defconstant +path-max+ 512)

(declaim (type (simple-array u32 (32)) *ar-id* *f-kind* *f-host* *f-ar* *d-index* *d-len*)
         (type u32 *fs-paths* *fs-buf* *fs-name* *fs-reads* *fs-opens*))
(defparameter *ar-id* (make-array 32 :element-type 'u32 :initial-element 0))     ; an archive: its ID + 1
(defparameter *f-kind* (make-array 32 :element-type 'u32 :initial-element 0))    ; 0 free, 1 RomFS, 2 host
(defparameter *f-host* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *f-ar* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *d-index* (make-array 32 :element-type 'u32 :initial-element 0))   ; a directory's next entry
(defparameter *d-len* (make-array 32 :element-type 'u32 :initial-element 0))     ; 0 free, else its path's length
(defparameter *fs-paths* 0)          ; the directories' host paths, +PATH-MAX+ each (guest memory, staged)
(defparameter *fs-buf* 0)            ; the host path being made
(defparameter *fs-name* 0)           ; an entry's name
(defparameter *fs-reads* 0)
(defparameter *fs-opens* 0)

(defun fs-reset ()
  (dotimes (i +fs-slots+) (setf (aref *ar-id* i) 0 (aref *f-kind* i) 0 (aref *d-len* i) 0))
  (setq *fs-paths* (stage-alloc (* +fs-slots+ +path-max+)) *fs-buf* (stage-alloc +path-max+)
        *fs-name* (stage-alloc 512) *fs-reads* 0 *fs-opens* 0)
  nil)

(defun free-slot (table)
  (declare (type (simple-array u32 (32)) table))
  (let ((r +fs-slots+))
    (declare (type u32 r))
    (dotimes (i +fs-slots+) (when (and (= r +fs-slots+) (= (aref table i) 0)) (setq r i)))
    r))

;;; ---- paths ---------------------------------------------------------------------------------------

(defun put-hex (ea v digits)
  "V as DIGITS hex digits at EA"
  (declare (type u32 ea digits) (type u64 v))
  (dotimes (k digits)
    (let ((d (logand (ash v (- (* 4 (- digits 1 k)))) 15)))
      (wr8 (+ ea k) (if (< d 10) (+ 48 d) (+ 87 d)))))
  nil)

(defun archive-root (id low)
  "the host path of archive ID's root at *FS-BUF* -> its length, 0 for an archive with none"
  (declare (type u32 id low))
  (let ((b *fs-buf*))
    (case id
      (9 (put-literal b "/3ds/sdmc"))
      (4 (let ((n (put-literal b "/3ds/save/"))) (put-hex (+ b n) *title-id* 16) (+ n 16)))
      ((6 7) (let ((n (put-literal b "/3ds/extdata/"))) (put-hex (+ b n) low 8) (+ n 8)))
      (t 0))))

(defun path-append (n type addr size)
  "the guest path (TYPE, SIZE bytes at ADDR) after the N bytes at *FS-BUF* -> the length, 0 for a path the
   kit does not take"
  (declare (type u32 n type addr size))
  (let ((b *fs-buf*) (k n) (bad 0))
    (declare (type u32 k bad))
    (case type
      (1 nil)                                      ; empty
      (3 (dotimes (i size)
           (let ((c (rd8 (+ addr i))))
             (cond ((= c 0) nil)
                   ((>= k (- +path-max+ 2)) (setq bad 1))
                   (t (wr8 (+ b k) c) (setq k (+ k 1)))))))
      (4 (dotimes (i (floor size 2))
           (let ((c (rd16 (+ addr (* 2 i)))))
             (cond ((= c 0) nil)
                   ((>= k (- +path-max+ 2)) (setq bad 1))
                   (t (wr8 (+ b k) (if (< c 128) c 63)) (setq k (+ k 1)))))))
      (2 (when (> size 0) (setq bad 1)))
      (t (setq bad 1)))
    ;; no ".." component reaches the host
    (dotimes (i (if (> k 1) (- k 1) 0))
      (when (and (= (rd8 (+ b i)) 46) (= (rd8 (+ b i 1)) 46)) (setq bad 1)))
    (if (= bad 1) 0 (if (= k 0) 1 k))))

(defun host-path (ar type addr size)
  "the host path of the guest path in archive slot AR at *FS-BUF* -> its length, 0 for none"
  (declare (type u32 ar type addr size))
  (let ((root (archive-root (- (aref *ar-id* ar) 1) 0)))
    (if (= root 0) 0 (path-append root type addr size))))

;;; ---- archives ------------------------------------------------------------------------------------

(defctr-service "snx::ctr::fs_wire" initialize +ok+)
(defctr-service "snx::ctr::fs_wire" initialize-with-sdk-version +ok+)

(defun archive-slot (handle)
  "the archive slot of an archive handle (u64), 32 for none"
  (declare (type u64 handle))
  (if (and (>= handle 1) (<= handle +fs-slots+) (/= (aref *ar-id* (- handle 1)) 0)) (- handle 1) +fs-slots+))

(defctr-service "snx::ctr::fs_wire" close-archive
  (let ((a (archive-slot archive)))
    (if (= a +fs-slots+) +r-invalid-handle+ (progn (setf (aref *ar-id* a) 0) +ok+))))

(defun archive-open (id)
  "archive ID opened -> its slot, 32 when it is not one the kit has (said once) or the table is full"
  (declare (type u32 id))
  (let ((a (free-slot *ar-id*)))
    (cond ((not (or (= id 3) (= id 4) (= id 6) (= id 7) (= id 9)))
           (when (first-time-p (+ #x30000000 id))
             (say 0 "ctr: fs: archive " (hex id 8) " is not described yet: not found (once)"))
           +fs-slots+)
          ((= a +fs-slots+) a)
          (t (setf (aref *ar-id* a) (+ id 1))
             ;; save data is there from its first opening
             (when (= id 4)
               (let ((n (archive-root 4 0)))
                 (host-fs-mkdir *fs-buf* 4) (host-fs-mkdir *fs-buf* 9) (host-fs-mkdir *fs-buf* n)))
             (when (= id 9)
               (let ((n (put-literal *fs-buf* "/3ds/sdmc"))) (host-fs-mkdir *fs-buf* 4) (host-fs-mkdir *fs-buf* n))
               (dsp-component-file *fs-buf*))
             a))))

;; OpenArchive(ID, path type, path size, the path as static buffer 0) -> the handle (u64)
(defctr-command "snx::ctr::fs_wire" #x80C (3 0)
  (let ((a (archive-open (in 1))))
    (if (= a +fs-slots+)
        +fs-not-found+
        (progn (out 2 (+ a 1)) (out 3 0) +ok+))))

;;; ---- files ---------------------------------------------------------------------------------------

(defun file-session (kind host ar)
  "a file of KIND (1 the RomFS, 2 a host file HOST) as a new session: its handle in words 2 and 3 (moved)
   -> a result"
  (declare (type u32 kind host ar))
  (let ((f (free-slot *f-kind*)))
    (if (= f +fs-slots+)
        +r-out-of-handles+
        (let ((o (session-new (iface-of "snx::ctr::file_wire"))))
          (if (= o 0)
              +r-out-of-memory+
              (progn
                (setf (aref *f-kind* f) kind (aref *f-host* f) host (aref *f-ar* f) ar (ob o) (+ f 1))
                (setq *fs-opens* (+ *fs-opens* 1))
                (let ((h (obj-handle o)))
                  (out 2 #x10) (out 3 h)
                  (if (= h 0) +r-out-of-handles+ +ok+))))))))

(defun host-flags (flags)
  "the FS's open flags (1 read, 2 write, 4 create) as the host's"
  (declare (type u32 flags))
  (logior (if (logbitp 1 flags) 2 0) (if (logbitp 2 flags) #o100 0)))

(defun open-in (ar type addr size flags)
  "the file of the guest path in archive slot AR opened as a session -> a result"
  (declare (type u32 ar type addr size flags))
  (let ((id (- (aref *ar-id* ar) 1)))
    (cond ((= id 3)
           (cond ((or (/= type 2) (< size 4) (/= (rd32 addr) 0))
                  (say 0 "ctr: fs: SelfNCCH's file " (hex (if (>= size 4) (rd32 addr) 0) 1)
                       " is not described yet (the RomFS, 0, is): not found")
                  +fs-not-found+)
                 ((= *romfs-file* #xFFFFFFFF) (say 0 "ctr: fs: the image has no RomFS") +fs-not-found+)
                 (t (file-session 1 0 ar))))
          (t (let ((n (host-path ar type addr size)))
               (if (= n 0)
                   +fs-bad-path+
                   (let ((h (host-fs-open *fs-buf* n (host-flags flags))))
                     (say 2 "ctr: fs: open " (text *fs-buf* n) " -> " (dec h))
                     (if (< h 0) +fs-not-found+ (file-session 2 h ar)))))))))

;; OpenFile(transaction, archive (u64), path type, path size, flags, attributes, the path as static
;; buffer 0) -> a moved handle
(defctr-command "snx::ctr::fs_wire" #x802 (1 2)
  (let ((a (archive-slot (rd64 (+ *cb* 8)))))
    (if (= a +fs-slots+) +r-invalid-handle+ (open-in a (in 4) (in 9) (in 5) (in 6)))))

;; OpenFileDirectly(transaction, archive ID, its path's type and size, the file path's type and size,
;; flags, attributes, the archive's path as static buffer 2, the file's as 0) -> a moved handle
(defctr-command "snx::ctr::fs_wire" #x803 (1 2)
  (let ((a (archive-open (in 2))))
    (if (= a +fs-slots+)
        +fs-not-found+
        (let ((r (open-in a (in 5) (in 12) (in 6) (in 7))))
          (setf (aref *ar-id* a) 0)
          r))))

(defun path-op (op ar type addr size)
  "OP (1 delete a file, 2 make a directory, 3 delete a directory) on the guest path -> a result"
  (declare (type u32 op ar type addr size))
  (let ((n (if (= ar +fs-slots+) 0 (host-path ar type addr size))))
    (if (= n 0)
        +fs-bad-path+
        (case op
          (1 (if (< (host-fs-unlink *fs-buf* n) 0) +fs-not-found+ +ok+))
          (2 (if (/= (host-fs-stat *fs-buf* n) -1) +fs-exists+ (progn (host-fs-mkdir *fs-buf* n) +ok+)))
          (t (if (< (host-fs-unlink *fs-buf* n) 0) +fs-not-found+ +ok+))))))

;; DeleteFile(transaction, archive, path type, size, the path)
(defctr-command "snx::ctr::fs_wire" #x804 (1 0) (path-op 1 (archive-slot (rd64 (+ *cb* 8))) (in 4) (in 7) (in 5)))
;; DeleteDirectory, DeleteDirectoryRecursively (the same layout)
(defctr-command "snx::ctr::fs_wire" #x806 (1 0) (path-op 3 (archive-slot (rd64 (+ *cb* 8))) (in 4) (in 7) (in 5)))
(defctr-command "snx::ctr::fs_wire" #x807 (1 0) (path-op 3 (archive-slot (rd64 (+ *cb* 8))) (in 4) (in 7) (in 5)))

;; CreateFile(transaction, archive, path type, size, attributes, the file's size (u64), the path)
(defctr-command "snx::ctr::fs_wire" #x808 (1 0)
  (let* ((a (archive-slot (rd64 (+ *cb* 8)))) (n (if (= a +fs-slots+) 0 (host-path a (in 4) (in 10) (in 5)))))
    (if (= n 0)
        +fs-bad-path+
        (let ((h (host-fs-open *fs-buf* n (logior 2 #o100 #o200))))
          (if (< h 0)
              +fs-exists+
              (let ((size (rd64 (+ *cb* 28))) (zero (stage-alloc #x1000)) (left 0))
                (declare (type u64 size left))
                ;; the file's size, as zeros
                (setq left size)
                (unless (= zero 0)
                  (host-mem-zero zero #x1000)
                  (loop while (> left 0)
                        do (host-fs-write h zero (min left #x1000))
                           (setq left (- left (min left #x1000)))))
                (host-fs-close h)
                +ok+))))))

;; CreateDirectory(transaction, archive, path type, size, attributes, the path)
(defctr-command "snx::ctr::fs_wire" #x809 (1 0) (path-op 2 (archive-slot (rd64 (+ *cb* 8))) (in 4) (in 8) (in 5)))

;; OpenDirectory(archive, path type, size, the path) -> a moved handle
(defctr-command "snx::ctr::fs_wire" #x80B (1 2)
  (let* ((a (archive-slot (rd64 (+ *cb* 4)))) (n (if (= a +fs-slots+) 0 (host-path a (in 3) (in 6) (in 4))))
         (d (free-slot *d-len*)))
    (cond ((= n 0) +fs-bad-path+)
          ((/= (host-fs-stat *fs-buf* n) -3) +fs-not-found+)
          ((= d +fs-slots+) +r-out-of-handles+)
          (t (let ((o (session-new (iface-of "xspe::ctr::dir"))))
               (if (= o 0)
                   +r-out-of-memory+
                   (progn
                     (guest-move (+ *fs-paths* (* d +path-max+)) *fs-buf* n)
                     (setf (aref *d-len* d) n (aref *d-index* d) 0 (ob o) (+ d 1))
                     (let ((h (obj-handle o))) (out 2 #x10) (out 3 h) (if (= h 0) +r-out-of-handles+ +ok+)))))))))

;; ControlArchive, GetFormatInfo, FormatSaveData: nothing to do on the host's directories
(defctr-command "snx::ctr::fs_wire" #x80D (1 0) +ok+)
(defctr-command "snx::ctr::fs_wire" #x84C (1 0) +ok+)
;; GetSdmcArchiveResource -> sector size, cluster size, clusters, free clusters: 1 GiB free
(defctr-command "snx::ctr::fs_wire" #x814 (5 0)
  (out 2 #x200) (out 3 #x8000) (out 4 #x10000) (out 5 #x8000) +ok+)
;; IsSdmcDetected, IsSdmcWritable -> 1
(defctr-command "snx::ctr::fs_wire" #x817 (2 0) (out 2 1) +ok+)
(defctr-command "snx::ctr::fs_wire" #x818 (2 0) (out 2 1) +ok+)
;; GetMediaType -> 1, the SD card
(defctr-command "snx::ctr::fs_wire" #x868 (2 0) (out 2 1) +ok+)
;; SetPriority, GetPriority
(defctr-command "snx::ctr::fs_wire" #x862 (1 0) +ok+)
(defctr-command "snx::ctr::fs_wire" #x863 (2 0) (out 2 0) +ok+)
;; GetProgramLaunchInfo(process ID) -> the program ID (u64), its media type
(defctr-command "snx::ctr::fs_wire" #x82F (5 0)
  (wr64 (+ *cb* 8) *title-id*) (out 4 1) (out 5 0) +ok+)

;;; ---- a file's session --------------------------------------------------------------------------------

(defun cur-file () (if (= (ob *ipc-obj*) 0) +fs-slots+ (- (ob *ipc-obj*) 1)))

(defun file-size (f)
  (declare (type u32 f))
  (if (= (aref *f-kind* f) 1)
      *romfs-size*
      (let ((s (host-fs-size (aref *f-host* f)))) (if (< s 0) 0 s))))

(defun file-read (f off ea n)
  "N bytes of file F from OFF to EA -> how many"
  (declare (type u32 f ea n) (type u64 off))
  (let* ((size (file-size f)) (k (if (>= off size) 0 (min n (- size off)))))
    (declare (type u64 size k))
    (setq *fs-reads* (+ *fs-reads* 1))
    (cond ((= k 0) 0)
          ((= (aref *f-kind* f) 1) (max 0 (host-file-read *romfs-file* (+ *romfs-lv3* off) ea k)))
          (t (host-fs-seek (aref *f-host* f) off 0)
             (max 0 (host-fs-read (aref *f-host* f) ea k))))))

;; Read(offset (u64), size, the buffer mapped for writing) -> the bytes read, the buffer's descriptor
(defun ipc-file-read ()
  (let ((f (cur-file)) (off (rd64 (+ *cb* 4))) (n (in 3)) (desc (in 4)) (ea (in 5)))
    (declare (type u32 f n desc ea) (type u64 off))
    (if (or (= f +fs-slots+) (= (aref *f-kind* f) 0))
        (ipc-error +r-invalid-handle+)
        (let ((got (file-read f off ea n)))
          (out 0 #x08020082) (out 1 0) (out 2 got) (out 3 desc) (out 4 ea))))
  nil)

;; Write(offset (u64), size, flags, the buffer mapped for reading) -> the bytes written
(defun ipc-file-write ()
  (let ((f (cur-file)) (off (rd64 (+ *cb* 4))) (n (in 3)) (desc (in 5)) (ea (in 6)))
    (declare (type u32 f n desc ea) (type u64 off))
    (if (or (= f +fs-slots+) (/= (aref *f-kind* f) 2))
        (ipc-error (if (= f +fs-slots+) +r-invalid-handle+ #xC8A04554))   ; the RomFS is read-only
        (progn
          (host-fs-seek (aref *f-host* f) off 0)
          (let ((put (host-fs-write (aref *f-host* f) ea n)))
            (out 0 #x08030082) (out 1 0) (out 2 (max 0 put)) (out 3 desc) (out 4 ea)))))
  nil)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (ctr-body-add "snx::ctr::file_wire" #x802 'ipc-file-read)
  (ctr-body-add "snx::ctr::file_wire" #x803 'ipc-file-write))

(defctr-service "snx::ctr::file_wire" get-size
  (let ((f (cur-file)))
    (if (= f +fs-slots+) +r-invalid-handle+ (progn (setq size (file-size f)) +ok+))))

(defun file-close (f)
  (declare (type u32 f))
  (when (and (< f +fs-slots+) (= (aref *f-kind* f) 2)) (host-fs-close (aref *f-host* f)))
  (when (< f +fs-slots+) (setf (aref *f-kind* f) 0))
  nil)

(defctr-service "snx::ctr::file_wire" close
  (file-close (cur-file))
  (setf (ob *ipc-obj*) 0)
  +ok+)

;; SetSize(u64): a host file grown with zeros
(defctr-command "snx::ctr::file_wire" #x805 (1 0)
  (let ((f (cur-file)) (size (rd64 (+ *cb* 4))))
    (when (and (< f +fs-slots+) (= (aref *f-kind* f) 2))
      (let ((have (file-size f)) (zero (stage-alloc #x1000)))
        (declare (type u64 have))
        (when (and (< have size) (/= zero 0))
          (host-mem-zero zero #x1000)
          (host-fs-seek (aref *f-host* f) have 0)
          (loop while (< have size)
                do (host-fs-write (aref *f-host* f) zero (min (- size have) #x1000))
                   (setq have (+ have (min (- size have) #x1000))))))))
  +ok+)
;; Flush
(defctr-command "snx::ctr::file_wire" #x809 (1 0) +ok+)
;; OpenLinkFile -> the same file, as a copied handle
(defctr-command "snx::ctr::file_wire" #x80C (1 2)
  (out 2 0) (out 3 (handle-new *ipc-obj*)) +ok+)

;;; ---- a directory's session ---------------------------------------------------------------------------

(defun cur-dir () (if (= (ob *ipc-obj*) 0) +fs-slots+ (- (ob *ipc-obj*) 1)))

;; Read(count, the entries' buffer mapped for writing) -> the entries read: #x228 bytes each, the
;; name in UTF-16 (#x20C bytes), the short name and extension, attributes at #x21C (bit 0 a
;; directory), the size at #x220
(defun ipc-dir-read ()
  (let ((d (cur-dir)) (count (in 1)) (desc (in 2)) (ea (in 3)) (got 0))
    (declare (type u32 d count desc ea got))
    (if (= d +fs-slots+)
        (ipc-error +r-invalid-handle+)
        (let ((path (+ *fs-paths* (* d +path-max+))) (go t))
          (loop while (and go (< got count))
                do (let ((r (host-fs-dirent path (aref *d-len* d) (aref *d-index* d) *fs-name* 255)))
                     (declare (type s32 r))
                     (if (< r 0)
                         (setq go nil)
                         (let ((e (+ ea (* got #x228))) (n (logand r #xFFFF)))
                           (host-mem-zero e #x228)
                           (dotimes (k (min n 261)) (wr16 (+ e (* 2 k)) (rd8 (+ *fs-name* k))))
                           (dotimes (k (min n 8)) (wr8 (+ e #x20C k) (upcase8 (rd8 (+ *fs-name* k)))))
                           (wr8 (+ e #x21A) 1)
                           (wr32 (+ e #x21C) (if (logbitp 16 r) 1 0))
                           (unless (logbitp 16 r)
                             ;; the size: the entry's own path, staged after the directory's
                             (let ((p (+ path (aref *d-len* d))))
                               (when (< (+ (aref *d-len* d) n 1) +path-max+)
                                 (wr8 p 47)
                                 (guest-move (+ p 1) *fs-name* n)
                                 (wr64 (+ e #x220) (max 0 (host-fs-stat path (+ (aref *d-len* d) n 1)))))))
                           (setf (aref *d-index* d) (+ (aref *d-index* d) 1))
                           (setq got (+ got 1))))))
          (out 0 #x08010082) (out 1 0) (out 2 got) (out 3 desc) (out 4 ea))))
  nil)
(eval-when (:compile-toplevel :load-toplevel :execute)
  (ctr-body-add "xspe::ctr::dir" #x801 'ipc-dir-read))

;; Close
(defctr-command "xspe::ctr::dir" #x802 (1 0)
  (let ((d (cur-dir))) (when (< d +fs-slots+) (setf (aref *d-len* d) 0)))
  (setf (ob *ipc-obj*) 0)
  +ok+)

(defun fs-gone (o)
  "a file's or a directory's session closed"
  (declare (type u32 o))
  (cond ((= (ob o) 0) nil)
        ((= (oa o) (iface-of "snx::ctr::file_wire")) (file-close (- (ob o) 1)))
        (t (setf (aref *d-len* (- (ob o) 1)) 0)))
  nil)
