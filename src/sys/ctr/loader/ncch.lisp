;;;; ncch.lisp - an NCCH: its header, the ExHeader, the ExeFS's .code placed as the process's segments, the RomFS, the SMDH.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The layouts are 3DBrew's "NCCH", "NCCH/Extended Header", "ExeFS",
;;;; "RomFS" and "SMDH" pages [3DBREW], as ScarletNX's loader reads them
;;;; [SCARLETNX src/3ds/loader/ncch.c, romfs.c, smdh.c]:
;;;;
;;;;   * the header (#x200 bytes): "NCCH" at #x100, the content size in media
;;;;     units of #x200 bytes at #x104, the program ID at #x118, the
;;;;     ExHeader's size at #x180 (#x400), the flags at #x188 (byte 5 the
;;;;     content type, bit 1 executable; byte 7 bit 2 NoCrypto), the ExeFS's
;;;;     offset and size (units) at #x1A0, the RomFS's at #x1B0;
;;;;   * the ExHeader at #x200: the code set's name (8 bytes), its flags at #xD
;;;;     (bit 0: .code is compressed), the text, read-only and data segments'
;;;;     address, pages and size at #x10, #x20, #x30, the main thread's stack
;;;;     size at #x1C, the BSS size at #x3C; the access control info at #x200:
;;;;     the program ID, the ARM11 local capabilities' flag 0 at #x20E (bits
;;;;     4-7 the Old 3DS system mode), the main thread's priority at #x20F,
;;;;     the kernel capabilities (28 words) at #x370;
;;;;   * the ExeFS: ten entries of a name (8 bytes), an offset and a size,
;;;;     the files from #x200;
;;;;   * the RomFS: the IVFC header, its level 3 (the file system) at the
;;;;     master hash's end (#x60 + its size) rounded up to level 3's block.
;;;;
;;;; An NCCH without NoCrypto is encrypted: refused, by name (its keys are a
;;;; later round of the port). The .code is staged, expanded (blz.lisp) and
;;;; each segment copied to its address; the RomFS is not read now: its
;;;; level 3's place in the host file is kept for fs:USER, which reads it
;;;; where it lies.

(in-package :sys.ctr)

;; the open image file and where the program's parts are in it
(declaim (type u32 *img-handle* *romfs-file* *image-kind* *bss-size* *stack-size* *main-prio* *title-len*
               *kernel-version* *system-mode* *region-lockout*)
         (type u64 *title-id* *code-name* *romfs-lv3* *romfs-size*)
         (type (simple-array u32 (3)) *seg-addr* *seg-pages* *seg-size*)
         (type (simple-array u32 (28)) *kernel-caps*)
         (type (simple-array u8 (64)) *title-text*))
(defparameter *img-handle* #xFFFFFFFF)
(defparameter *romfs-file* #xFFFFFFFF)        ; the host file the RomFS is read from, #xFFFFFFFF none
(defparameter *romfs-lv3* 0)                  ; its level 3's offset in that file
(defparameter *romfs-size* 0)                 ; level 3's size
(defparameter *image-kind* 0)                 ; 1 CIA, 2 NCSD, 3 NCCH, 4 3DSX
(defparameter *title-id* 0)
(defparameter *code-name* 0)
(defparameter *seg-addr* (make-array 3 :element-type 'u32 :initial-element 0))
(defparameter *seg-pages* (make-array 3 :element-type 'u32 :initial-element 0))
(defparameter *seg-size* (make-array 3 :element-type 'u32 :initial-element 0))
(defparameter *bss-size* 0)
(defparameter *stack-size* #x4000)
(defparameter *main-prio* #x30)
(defparameter *kernel-version* 0)
(defparameter *system-mode* 0)
(defparameter *region-lockout* 0)
(defparameter *kernel-caps* (make-array 28 :element-type 'u32 :initial-element #xFFFFFFFF))
(defparameter *title-text* (make-array 64 :element-type 'u8 :initial-element 0))
(defparameter *title-len* 0)

(defconstant +kind-cia+ 1)
(defconstant +kind-ncsd+ 2)
(defconstant +kind-ncch+ 3)
(defconstant +kind-3dsx+ 4)

(defun be16 (ea) (declare (type u32 ea)) (mem-read 16 ea :be))
(defun be32 (ea) (declare (type u32 ea)) (mem-read 32 ea :be))
(defun be64 (ea) (declare (type u32 ea)) (mem-read 64 ea :be))

(defun stage-read (off n)
  "N bytes of the image file from OFF, into the staging area -> their address, 0 when the file is short"
  (declare (type u64 off) (type u32 n))
  (let ((ea (stage-alloc (max n 64))))
    (if (or (= ea 0) (/= (host-file-read *img-handle* off ea n) n)) 0 ea)))

;;; ---- the SMDH: the title's name and regions ----------------------------------------------------------

(defun smdh-read (ea size)
  "the SMDH at EA (SIZE bytes): its English short title (as ASCII; another character as ?) and its region
   lockout"
  (declare (type u32 ea size))
  (when (and (>= size #x36C0) (bytes= ea "SMDH"))
    ;; the titles from 8, #x200 each, in language order (1 English): the short one #x80 bytes of UTF-16
    (let ((at (+ ea 8 #x200)) (n 0))
      (declare (type u32 n))
      (when (= (rd16 at) 0) (setq at (+ ea 8)))
      (loop while (and (< n 64) (/= (rd16 (+ at (* 2 n))) 0))
            do (let ((c (rd16 (+ at (* 2 n)))))
                 (setf (aref *title-text* n) (if (and (>= c 32) (< c 127)) c 63)))
               (setq n (+ n 1)))
      (setq *title-len* n *region-lockout* (rd32 (+ ea #x2018)))))
  nil)

(defun say-title ()
  "the title's name, staged to be written"
  (let ((ea (stage-alloc 64)))
    (when (and (> *title-len* 0) (/= ea 0))
      (dotimes (i *title-len*) (wr8 (+ ea i) (aref *title-text* i)))
      (say 1 "ctr: title " (text ea *title-len*))))
  nil)

;;; ---- the NCCH ---------------------------------------------------------------------------------------

(defun place-code (code total)
  "the expanded .code at CODE (TOTAL bytes) copied to its segments, the BSS zeroed after the data, each
   segment mapped with its state and permissions and given FCRAM's pages"
  (declare (type u32 code total) (ignorable total))
  (let ((off 0))
    (declare (type u32 off))
    (dotimes (i 3)
      (let* ((a (aref *seg-addr* i)) (bytes (* (aref *seg-pages* i) +page+))
             (size (if (= i 2) (+ bytes (* (ceiling *bss-size* +page+) +page+)) bytes)))
        (declare (type u32 a bytes size))
        (when (> size 0)
          (guest-move a (+ code off) bytes)
          (when (> size bytes) (host-mem-zero (+ a bytes) (- size bytes)))
          (fc-alloc a size 1)
          (ctr-map a size (if (= i 2) +ms-private+ +ms-code+)
                   (case i (0 (logior +perm-r+ +perm-x+)) (1 +perm-r+) (t (logior +perm-r+ +perm-w+)))))
        (setq off (+ off bytes)))))
  nil)

(defun romfs-at (off size)
  "the RomFS of SIZE bytes at OFF of the image file: its level 3 kept"
  (declare (type u64 off size))
  (when (> size 0)
    (let ((h (stage-read off #x60)))
      (when (and (/= h 0) (bytes= h "IVFC"))
        (let* ((master (rd32 (+ h 8))) (block (ash 1 (logand (rd32 (+ h #x4C)) 31)))
               (lv3 (* (ceiling (+ #x60 master) block) block)))
          (declare (type u64 master block lv3))
          (setq *romfs-file* *img-handle* *romfs-lv3* (+ off lv3) *romfs-size* (rd64 (+ h #x44)))
          (say 1 "ctr: RomFS level 3 at " (hex *romfs-lv3* 1) ", " (udec *romfs-size*) " bytes")))))
  nil)

(defun ncch-load (base size)
  "the NCCH at BASE of the image file (SIZE bytes, 0: unknown): the process's code placed, the ExHeader's
   parameters kept -> FMT-OK or an error (said)"
  (declare (type u64 base size) (ignorable size))
  (let ((h (stage-read base #x200)))
    (cond ((or (= h 0) (not (bytes= (+ h #x100) "NCCH")))
           (say 0 "ctr: no NCCH at " (hex base 1)) fmt-e-format)
          ((not (logbitp 2 (rd8 (+ h #x18F))))
           (say 0 "ctr: the NCCH is encrypted (no NoCrypto flag): its keys are not described yet, a decrypted"
                " image runs")
           fmt-e-nokey)
          ((not (logbitp 1 (rd8 (+ h #x18D))))
           (say 0 "ctr: the NCCH is no executable (content type " (hex (rd8 (+ h #x18D)) 2) ")") fmt-e-unsupported)
          (t
           (let ((x (stage-read (+ base #x200) #x400))
                 (exefs (+ base (* #x200 (rd32 (+ h #x1A0)))))
                 (romfs (+ base (* #x200 (rd32 (+ h #x1B0))))) (romfs-size (* #x200 (rd32 (+ h #x1B4)))))
             (declare (type u64 exefs romfs romfs-size))
             (if (= x 0)
                 fmt-e-format
                 (progn
                   (setq *code-name* (rd64 x) *title-id* (rd64 (+ x #x200)) *stack-size* (rd32 (+ x #x1C))
                         *bss-size* (rd32 (+ x #x3C)) *main-prio* (rd8 (+ x #x20F))
                         *system-mode* (ash (rd8 (+ x #x20E)) -4))
                   (mem-set-mode *system-mode*)
                   (dotimes (i 3)
                     (setf (aref *seg-addr* i) (rd32 (+ x #x10 (* i #x10)))
                           (aref *seg-pages* i) (rd32 (+ x #x14 (* i #x10)))
                           (aref *seg-size* i) (rd32 (+ x #x18 (* i #x10)))))
                   (dotimes (i 28)
                     (let ((d (rd32 (+ x #x370 (* 4 i)))))
                       (setf (aref *kernel-caps* i) d)
                       (when (= (logand (ash d -20) #xFE0) #xFC0) (setq *kernel-version* (logand d #xFFFF)))))
                   (mem-set-linear *kernel-version*)
                   (exefs-load exefs (logand (rd8 (+ x #xD)) 1) romfs romfs-size))))))))

(defun exefs-load (exefs compressed romfs romfs-size)
  "the ExeFS at EXEFS: its .code (COMPRESSED: BLZ) placed, its icon's SMDH read; the RomFS kept"
  (declare (type u64 exefs romfs romfs-size) (type u32 compressed))
  (let ((e (stage-read exefs #x200)) (code-at 0) (code-size 0) (found 0)
        (total (* +page+ (+ (aref *seg-pages* 0) (aref *seg-pages* 1) (aref *seg-pages* 2)))))
    (declare (type u64 code-at) (type u32 code-size found total))
    (if (= e 0)
        fmt-e-format
        (progn
          (dotimes (i 10)
            (let ((n (+ e (* i 16))))
              (cond ((bytes= n ".code")
                     (setq found 1 code-at (+ exefs #x200 (rd32 (+ n 8))) code-size (rd32 (+ n 12))))
                    ((bytes= n "icon")
                     (let* ((size (rd32 (+ n 12))) (s (stage-read (+ exefs #x200 (rd32 (+ n 8))) size)))
                       (unless (= s 0) (smdh-read s size)))))))
          (let ((c (stage-alloc (max total code-size))))
            (cond ((or (= found 0) (= code-size 0) (= c 0) (> code-size total))
                   (say 0 "ctr: the ExeFS has no .code that fits its segments") fmt-e-format)
                  ((/= (host-file-read *img-handle* code-at c code-size) code-size) fmt-e-io)
                  ((and (= compressed 1) (or (< code-size 8) (> (+ code-size (rd32 (+ c code-size -4))) total)
                                       (= (blz-expand c code-size (+ code-size (rd32 (+ c code-size -4)))) 0)))
                   (say 0 "ctr: the ExHeader marks .code compressed, and its " (udec code-size)
                        " bytes are no BLZ stream of its segments' size")
                   fmt-e-format)
                  (t
                   (say 1 "ctr: .code " (udec code-size) " bytes (BLZ " (udec compressed) "), text "
                        (hex (aref *seg-addr* 0) 8) " " (udec (aref *seg-pages* 0)) " pages, rodata "
                        (hex (aref *seg-addr* 1) 8) " " (udec (aref *seg-pages* 1)) ", data "
                        (hex (aref *seg-addr* 2) 8) " " (udec (aref *seg-pages* 2)) ", bss " (hex *bss-size* 1))
                   (place-code c total)
                   (romfs-at romfs romfs-size)
                   fmt-ok)))))))
