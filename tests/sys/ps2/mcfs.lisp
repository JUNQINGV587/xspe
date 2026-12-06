;;;; mcfs.lisp - tests of the memory card's file system as MCMAN keeps it (src/sys/ps2/mcfs.lisp).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A card formatted in memory (no file behind it) and used through MCMAN's calls, each answer the one [PS2SDK]
;;;; mcman's code gives (ps2mc_fio.c, main.c, mcdev.c, read for facts): the format's superblock and root, the ECC
;;;; of a page as McDataChecksum makes it, a directory made and made again, a file written across clusters and
;;;; read back, its stat, a directory listed, the three handles, a file created over another, a directory grown
;;;; past its cluster, removals, the free clusters before and after; and FILEIO's errors for them.

(in-package :sys.ps2)

(declaim (type (unsigned-byte 32) *fails*))
(defparameter *fails* 0)

(defmacro check (label got want)
  `(let ((g (wrap 32 ,got)) (w (wrap 32 ,want)))
     (if (= g w)
         (progn (host-write-string ,(format nil "ok ~A" label)) (host-newline))
         (progn (setq *fails* (+ *fails* 1))
                (host-write-string ,(format nil "FAIL ~A: got " label)) (host-write-hex g 8)
                (host-write-string " want ") (host-write-hex w 8) (host-newline)))))

;; a path as guest bytes at flat #x200000, NUL-ended -> its address
(defmacro path (s)
  `(progn ,@(loop for c across s for k from 0 collect `(ram-write8 (+ #x200000 ,k) ,(char-code c)))
          (ram-write8 (+ #x200000 ,(length s)) 0)
          #x200000))

(defconstant +buf+ #x210000)              ; data written and read

;; FORM for each of /SAVE/f0 .. /SAVE/f3, :NAME standing for the name
(defmacro each-f (form)
  `(progn ,@(loop for k below 4 collect (subst (format nil "/SAVE/f~D" k) :name form))))

(define-entry main "main" ()
  (setf (aref *mc-on* 0) 1)
  (mcfs-format 0)
  ;; the format (mcman_format2 on a card with no bad block)
  (check "formatted: the superblock's magic" (if (mcfs-formatted-p 0) 1 0) 1)
  (check "the first allocatable cluster" (mcfs-r32 0 #x34) 41)
  (check "the indirect FAT cluster" (mcfs-r32 0 #x50) 8)
  (check "the FAT's first cluster, in the indirect FAT" (mcfs-r32 0 (* 8 1024)) 9)
  (check "the allocatable clusters" (mcfs-r32 0 #x170) 8001)
  (check "type 2, flags #x52" (logand (mcfs-r32 0 #x150) #xFFFF) #x5202)
  (check "the root's \".\": mode #x8427" (mcfs-mode 0 (* 41 1024)) #x8427)
  (check "the root's \".\": length 2" (mcfs-r32 0 (+ (* 41 1024) 4)) 2)
  (check "the root's \"..\": mode #xA426, hidden" (mcfs-mode 0 (+ (* 41 1024) 512)) #xA426)
  (check "the root's cluster is in use, the last of its chain" (mcfs-fat 0 0) #xFFFFFFFF)
  (check "the next is free" (mcfs-fat 0 1) #x7FFFFFFF)
  (check "free clusters: all but the root's" (mcfs-free-clusters 0) 8000)
  (check "a page not written is erased" (mcfs-r32 0 (* 100 1024)) #xFFFFFFFF)
  ;; McDataChecksum by its definition: a 128-byte part of zeros gives 77h 7Fh 7Fh; a 1 at byte 0 the xor entry
  ;; 87h, so ~87h & 77h = 70h, ~(~0) = 0, ~0 & 7Fh = 7Fh; a 1 at byte 5 of the next part 70h, 5, ~5 & 7Fh = 7Ah
  (check "the xor entry of 01h (mcman_xortable[1])" (mcfs-xor 1) #x87)
  (check "the xor entry of 10h" (mcfs-xor #x10) #xC3)
  (check "the xor entry of 80h" (mcfs-xor #x80) #xF0)
  (check "the xor entry of 0Fh" (mcfs-xor #x0F) 0)
  (let ((b (* 1 +mc-bytes+)))
    (dotimes (i 512) (setf (aref *mc-data* (+ b i)) 0))
    (setf (aref *mc-data* b) 1 (aref *mc-data* (+ b 128 5)) 1)
    (mcfs-page-ecc 1 0)
    (check "ECC, part 0" (logior (aref *mc-data* (+ b 512)) (ash (aref *mc-data* (+ b 513)) 8)
                                 (ash (aref *mc-data* (+ b 514)) 16)) #x7F0070)
    (check "ECC, part 1" (logior (aref *mc-data* (+ b 515)) (ash (aref *mc-data* (+ b 516)) 8)
                                 (ash (aref *mc-data* (+ b 517)) 16)) #x7A0570)
    (check "ECC, part 2 of zeros" (logior (aref *mc-data* (+ b 518)) (ash (aref *mc-data* (+ b 519)) 8)
                                          (ash (aref *mc-data* (+ b 520)) 16)) #x7F7F77)
    (check "the spare's last four bytes" (logior (aref *mc-data* (+ b 524)) (aref *mc-data* (+ b 527))) 0))
  ;; directories
  (check "mkdir /SAVE" (mcfs-open 0 (path "/SAVE") #x40) 0)
  (check "mkdir /SAVE again: no entry (MCMAN's answer to a name taken)" (mcfs-open 0 (path "/SAVE") #x40) -4)
  (check "  through FILEIO: ENOENT" (mcfs-ioerr -4) -2)
  (check "mkdir /NONE/X: no entry" (mcfs-open 0 (path "/NONE/X") #x40) -4)
  (check "the root's length now 3" (mcfs-r32 0 (+ (* 41 1024) 4)) 3)
  (check "free: the root's second cluster (its third entry) and the directory's" (mcfs-free-clusters 0) 7998)
  ;; a file across two clusters
  (dotimes (i 1500) (ram-write8 (+ +buf+ i) (logand (* i 7) #xFF)))
  (let ((h (mcfs-open 0 (path "/SAVE/data.bin") #x202)))
    (check "open /SAVE/data.bin to create, write: handle 0" h 0)
    (check "write 1500 bytes" (mcfs-write h +buf+ 1500) 1500)
    (check "close" (mcfs-close h) 0))
  (check "free: /SAVE's second cluster (its third entry) and two for 1500 bytes" (mcfs-free-clusters 0) 7995)
  (check "getstat /SAVE/data.bin" (mcfs-getstat 0 (path "/SAVE/data.bin") #x220000) 0)
  (check "  mode: rwx and a file (#x17)" (ram-read32 #x220000) #x17)
  (check "  size 1500" (ram-read32 #x220008) 1500)
  (check "  the entry's closed bit, set at the close of a file written" (logand (mcfs-mode 0 (mcfs-entry 0 *mcf-cl* *mcf-idx*)) #x80) #x80)
  (dotimes (i 1500) (ram-write8 (+ +buf+ i) 0))
  (let ((h (mcfs-open 0 (path "/SAVE/data.bin") 1)) (same 1))
    (check "open to read" h 0)
    (check "read 2000: the 1500 there" (mcfs-read h +buf+ 2000) 1500)
    (dotimes (i 1500) (unless (= (ram-read8 (+ +buf+ i)) (logand (* i 7) #xFF)) (setq same 0)))
    (check "  the bytes written" same 1)
    (check "write on a handle open to read: denied" (mcfs-write h +buf+ 1) -5)
    (check "close" (mcfs-close h) 0))
  (check "open /SAVE/none: no entry" (mcfs-open 0 (path "/SAVE/none") 1) -4)
  ;; the three handles
  (let ((a (mcfs-open 0 (path "/SAVE/data.bin") 1)) (b (mcfs-open 0 (path "/SAVE/data.bin") 1))
        (c (mcfs-open 0 (path "/SAVE/data.bin") 1)))
    (check "a fourth handle: none left" (mcfs-open 0 (path "/SAVE/data.bin") 1) -7)
    (check "  through FILEIO: EMFILE" (mcfs-ioerr -7) -24)
    (check "remove a file open: denied" (mcfs-delete 0 (path "/SAVE/data.bin")) -5)
    (mcfs-close a) (mcfs-close b) (mcfs-close c))
  ;; a file created over itself: the old chain freed, the same entry taken again
  (let ((h (mcfs-open 0 (path "/SAVE/data.bin") #x202)))
    (check "create over the old file" h 0)
    (check "  its two clusters free again" (mcfs-free-clusters 0) 7997)
    (check "  write 10" (mcfs-write h +buf+ 10) 10)
    (mcfs-close h))
  (check "  size 10" (progn (mcfs-getstat 0 (path "/SAVE/data.bin") #x220000) (ram-read32 #x220008)) 10)
  (check "/SAVE's length still 3 (., .., data.bin)"
         (progn (mcfs-find 0 (path "/SAVE")) (mcfs-r32 0 (+ (mcfs-entry 0 *mcf-cl* *mcf-idx*) 4))) 3)
  ;; a directory grown past its first cluster (two entries a cluster)
  (each-f (let ((h (mcfs-open 0 (path :name) #x202))) (mcfs-close h)))
  (check "/SAVE's length 7" (progn (mcfs-find 0 (path "/SAVE")) (mcfs-r32 0 (+ (mcfs-entry 0 *mcf-cl* *mcf-idx*) 4))) 7)
  (check "/SAVE/f3, in its fourth cluster, found" (mcfs-find 0 (path "/SAVE/f3")) 0)
  ;; a directory listed: ".", "..", data.bin, f0 .. f3
  (let ((h (mcfs-open 0 (path "/SAVE") 0)) (n 0))
    (check "dopen /SAVE: a directory's handle" (aref *mch-state* h) 2)
    (loop (let ((e (mcfs-dread h))) (when (>= e #xFFFFFFFE) (return)) (setq n (+ n 1))))
    (check "  its entries, . and .. among them" n 7)
    (mcfs-close h))
  ;; removals
  (check "rmdir /SAVE with files: not empty" (mcfs-delete 0 (path "/SAVE")) -6)
  (check "  through FILEIO: EEXIST" (mcfs-ioerr -6) -17)
  (each-f (mcfs-delete 0 (path :name)))
  (check "remove /SAVE/data.bin" (mcfs-delete 0 (path "/SAVE/data.bin")) 0)
  (check "remove it again: no entry" (mcfs-delete 0 (path "/SAVE/data.bin")) -4)
  (check "rmdir /SAVE, empty" (mcfs-delete 0 (path "/SAVE")) 0)
  (check "getstat /SAVE: no entry" (mcfs-getstat 0 (path "/SAVE") #x220000) -4)
  (check "free: every cluster but the root's two (a removed entry's place stays)" (mcfs-free-clusters 0) 7999)
  (check "an unformatted card: not formatted" (progn (dotimes (i 4) (setf (aref *mc-data* i) #xFF))
                                                     (mcfs-open 0 (path "/x") 1)) -2)
  (check "  through FILEIO: EFORMAT" (mcfs-ioerr -2) -47)
  nil)

#-ctil (main)
