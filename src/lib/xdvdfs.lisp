;;;; xdvdfs.lisp - XDVDFS (XISO) images: the volume, the directory trees, files by path.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The file system of the Xbox's game discs [XBOXDEVWIKI] ("XDVDFS") [XDVDFS]:
;;;; 2048-byte sectors; the volume descriptor is sector 32 of the game
;;;; partition, with "MICROSOFT*XBOX*MEDIA" at bytes 0 and 7ECH, the root
;;;; directory's sector at 14H and its size in bytes at 18H. An XISO image
;;;; is the game partition alone. (A whole disc's image, with the video
;;;; partition before it, is refused: FMT-E-FORMAT.)
;;;;
;;;; A directory is a table of entries in its own sectors. Each entry is a
;;;; node of a binary search tree: its left subtree's offset and its right
;;;; subtree's (16 bits each, in 4-byte units from the table's start; 0 or
;;;; FFFFH: none), the file's first sector and size (32 bits each), its
;;;; attributes (bit 4: a directory), the name's length and the name. An
;;;; entry starts on 4 bytes and does not cross a sector; FFH bytes pad a
;;;; sector's end. The first entry, at offset 0, is the tree's root. The
;;;; names compare byte by byte in upper case, a shorter name before a
;;;; longer one with the same start (xdvdfs-core's cmp_ignore_case_utf8):
;;;; a lower name is in the left subtree. An empty directory has size 0.
;;;;
;;;; (xdvd-attach h) takes the image open as host file H and reads its
;;;; volume -> 0 or an error; (xdvd-find lba size name len) finds the
;;;; LEN-byte NAME in the directory at LBA (SIZE bytes) -> 0 with
;;;; *XDVD-FILE-LBA*, *XDVD-FILE-SIZE*, *XDVD-FILE-ATTR*, or
;;;; FMT-E-NOTFOUND; (xdvd-lookup path len) the same for a path whose parts
;;;; are separated by '\' or '/' (a leading one is the root); (xdvd-read
;;;; lba size off n ea) reads N bytes at byte OFF of the file at LBA (SIZE
;;;; bytes) to EA -> the bytes read; (xdvd-entry lba size index) the
;;;; INDEX-th entry of a directory, in the tree's preorder, -> 0 with the
;;;; *XDVD-FILE-* values and its name (*XDVD-NAME*, *XDVD-NAME-LEN*
;;;; bytes), or FMT-E-NOTFOUND past the last.

(in-package :lib)

(defconstant xdvd-sector 2048)
(defconstant xdvd-volume-sector 32)
(defconstant xdvd-attr-dir #x10)
(defconstant xdvd-stack-max 256)               ; the deepest tree a walk follows

(declaim (type (signed-byte 32) *xdvd-handle*)
         (type u64 *xdvd-base*)
         (type u32 *xdvd-root-lba* *xdvd-root-size* *xdvd-file-lba* *xdvd-file-size* *xdvd-file-attr*
               *xdvd-buf* *xdvd-name* *xdvd-name-len*)
         (type (simple-array u16 (256)) *xdvd-stack*))
(defparameter *xdvd-handle* -1)
(defparameter *xdvd-base* 0)            ; the game partition's byte offset in the image
(defparameter *xdvd-root-lba* 0)
(defparameter *xdvd-root-size* 0)
(defparameter *xdvd-file-lba* 0)
(defparameter *xdvd-file-size* 0)
(defparameter *xdvd-file-attr* 0)
(defparameter *xdvd-buf* 0)             ; staging: the volume descriptor, then an entry (14 + 255 bytes)
(defparameter *xdvd-name* 0)            ; the name of the entry last read (in *XDVD-BUF*)
(defparameter *xdvd-name-len* 0)
(defparameter *xdvd-stack* (make-array 256 :element-type 'u16 :initial-element 0))

(defun xdvd-read-at (off n ea)
  "N bytes at byte OFF of the game partition to EA -> 0, or FMT-E-IO when fewer"
  (declare (type u64 off) (type u32 n ea))
  (if (= (host-file-read *xdvd-handle* (+ *xdvd-base* off) ea n) n) 0 fmt-e-io))

(defun xdvd-volume-p ()
  "T when the sector at *XDVD-BASE* + 32 sectors is a volume descriptor (both magics)"
  (and (= (xdvd-read-at (* xdvd-volume-sector xdvd-sector) xdvd-sector *xdvd-buf*) 0)
       (bytes= *xdvd-buf* "MICROSOFT*XBOX*MEDIA")
       (bytes= (+ *xdvd-buf* #x7EC) "MICROSOFT*XBOX*MEDIA")))

(defun xdvd-attach (h)
  "take the image open as host file H: its game partition's volume -> 0, or FMT-E-FORMAT"
  (declare (type s32 h))
  (setq *xdvd-handle* h *xdvd-buf* (stage-alloc xdvd-sector) *xdvd-base* 0)
  (unless (xdvd-volume-p) (return-from xdvd-attach fmt-e-format))
  (setq *xdvd-root-lba* (mem-read 32 (+ *xdvd-buf* #x14) :le)
        *xdvd-root-size* (mem-read 32 (+ *xdvd-buf* #x18) :le))
  0)

;;; ---- entries ---------------------------------------------------------------------------------

(defun xdvd-node (lba size off)
  "read the entry at byte OFF of the directory at LBA (SIZE bytes) to *XDVD-BUF* -> T, or NIL when OFF is
   past the table or the bytes there are padding (all FFH or all 0)"
  (declare (type u32 lba size off))
  (when (>= (+ off 14) (+ size 1)) (return-from xdvd-node nil))
  (let* ((b *xdvd-buf*) (room (- xdvd-sector (mod off xdvd-sector))) (n (min room 269)))
    (declare (type u32 b room n))
    (unless (= (xdvd-read-at (+ (* lba xdvd-sector) off) n b) 0) (return-from xdvd-node nil))
    (let ((ff t) (zero t))
      (dotimes (i 14)
        (let ((c (mem-read 8 (+ b i))))
          (unless (= c #xFF) (setq ff nil))
          (unless (= c 0) (setq zero nil))))
      (when (or ff zero) (return-from xdvd-node nil)))
    (setq *xdvd-file-lba* (mem-read 32 (+ b 4) :le)
          *xdvd-file-size* (mem-read 32 (+ b 8) :le)
          *xdvd-file-attr* (mem-read 8 (+ b 12))
          *xdvd-name* (+ b 14)
          *xdvd-name-len* (min (mem-read 8 (+ b 13)) (- n 14)))
    t))

(defmacro xdvd-left () `(mem-read 16 *xdvd-buf* :le))
(defmacro xdvd-right () `(mem-read 16 (+ *xdvd-buf* 2) :le))
(defmacro xdvd-child-p (c) `(and (/= ,c 0) (/= ,c #xFFFF)))

(defun xdvd-compare (name len)
  "the LEN-byte NAME against the entry's name in *XDVD-BUF*, in upper case: -1 before, 0 equal, 1 after"
  (declare (type u32 name len))
  (let ((n (min len *xdvd-name-len*)))
    (declare (type u32 n))
    (dotimes (i n)
      (let ((a (upcase8 (mem-read 8 (+ name i)))) (b (upcase8 (mem-read 8 (+ *xdvd-name* i)))))
        (cond ((< a b) (return-from xdvd-compare -1))
              ((> a b) (return-from xdvd-compare 1)))))
    (cond ((< len *xdvd-name-len*) -1)
          ((> len *xdvd-name-len*) 1)
          (t 0))))

(defun xdvd-find (lba size name len)
  "the LEN-byte NAME in the directory at LBA (SIZE bytes), down its tree -> 0 with *XDVD-FILE-LBA*,
   *XDVD-FILE-SIZE* and *XDVD-FILE-ATTR*, or FMT-E-NOTFOUND"
  (declare (type u32 lba size name len))
  (let ((off 0) (steps 0))
    (declare (type u32 off steps))
    (loop
      (unless (and (< steps 65536) (xdvd-node lba size off)) (return fmt-e-notfound))
      (let ((c (xdvd-compare name len)))
        (when (= c 0) (return 0))
        (let ((next (if (< c 0) (xdvd-left) (xdvd-right))))
          (unless (xdvd-child-p next) (return fmt-e-notfound))
          (setq off (* 4 next) steps (+ steps 1)))))))

(defun xdvd-lookup (path len)
  "the file whose path (LEN bytes at PATH, parts separated by '\\' or '/') names -> 0 with the
   *XDVD-FILE-* values, or FMT-E-NOTFOUND; the empty path is the root"
  (declare (type u32 path len))
  (let ((lba *xdvd-root-lba*) (size *xdvd-root-size*) (attr xdvd-attr-dir) (start 0))
    (declare (type u32 lba size attr start))
    (loop while (< start len) do
      (let ((end start))
        (declare (type u32 end))
        (loop while (and (< end len) (/= (mem-read 8 (+ path end)) 92) (/= (mem-read 8 (+ path end)) 47))
              do (setq end (+ end 1)))
        (when (> end start)
          (when (= (logand attr xdvd-attr-dir) 0) (return-from xdvd-lookup fmt-e-notfound))
          (unless (= (xdvd-find lba size (+ path start) (- end start)) 0) (return-from xdvd-lookup fmt-e-notfound))
          (setq lba *xdvd-file-lba* size *xdvd-file-size* attr *xdvd-file-attr*))
        (setq start (+ end 1))))
    (setq *xdvd-file-lba* lba *xdvd-file-size* size *xdvd-file-attr* attr)
    0))

(defun xdvd-entry (lba size index)
  "the INDEX-th entry (from 0) of the directory at LBA (SIZE bytes) in the tree's preorder -> 0 with the
   *XDVD-FILE-* values and *XDVD-NAME*, or FMT-E-NOTFOUND"
  (declare (type u32 lba size index))
  (let ((sp 1) (k 0))
    (declare (type u32 sp k))
    (setf (aref *xdvd-stack* 0) 0)
    (loop while (> sp 0) do
      (setq sp (- sp 1))
      (let ((off (* 4 (aref *xdvd-stack* sp))))
        (declare (type u32 off))
        (when (xdvd-node lba size off)
          (when (= k index) (return-from xdvd-entry 0))
          (setq k (+ k 1))
          (let ((l (xdvd-left)) (r (xdvd-right)))
            (when (and (xdvd-child-p r) (< sp xdvd-stack-max))
              (setf (aref *xdvd-stack* sp) r) (setq sp (+ sp 1)))
            (when (and (xdvd-child-p l) (< sp xdvd-stack-max))
              (setf (aref *xdvd-stack* sp) l) (setq sp (+ sp 1)))))))
    fmt-e-notfound))

(defun xdvd-read (lba size off n ea)
  "N bytes at byte OFF of the file at LBA (SIZE bytes) to EA, no further than its end -> the bytes read,
   or FMT-E-IO"
  (declare (type u32 lba size off n ea))
  (if (>= off size)
      0
      (let ((k (min n (- size off))))
        (declare (type u32 k))
        (if (= (xdvd-read-at (+ (* lba xdvd-sector) off) k ea) 0) k fmt-e-io))))
