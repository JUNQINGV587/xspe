;;;; vpk.lisp - a VPK installed into ux0:app/<title ID>, as the console's installers do, before the game loads.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A VPK is a zip of a game's folder as app0: shows it (eboot.bin,
;;;; sce_sys/param.sfo, the game's files), its members stored or deflated
;;;; [SCARLETNX src/vita/loader/vpk.h]. The console runs none: an installer
;;;; unpacks it into ux0:app/<title ID>, the TITLE_ID of its param.sfo (four
;;;; capital letters and five digits). (vpk-install path len out) does that in
;;;; the platform's file system, FS-ROOT/vita/ux0/app/<title ID> (hle/io.lisp's
;;;; ux0:), and the game then loads from there (*GAME-FS*, gamefs.lisp).
;;;;
;;;; Every member is checked before one is written: a name that leaves the
;;;; folder (empty, absolute, a ".." part, a ":" or a "\"), an encrypted
;;;; member, a method other than stored or deflated, zip64's sizes, and a
;;;; stored member whose two sizes differ are refused, said with the member's
;;;; name and the value. A member whose data does not inflate to its size or
;;;; fails its CRC-32 stops the install there, the members before it written.
;;;; A member whose file there has its size and its CRC-32 already is not
;;;; written again, so a VPK installed again writes nothing; a file there that
;;;; the VPK does not carry stays. A member is read whole into the staging
;;;; area, its data and its bytes inflated (512 MiB, lib/util.lisp).
;;;;
;;;; The zip's records [APPNOTE 4.3.7, 4.3.12, 4.3.16]: the end of central
;;;; directory record (50 4B 05 06, 22 bytes and a comment of up to 65535)
;;;; ends the file: its entry count at 10, the central directory's size at 12
;;;; and its offset at 16. A central directory header (50 4B 01 02, 46 bytes,
;;;; then the name, the extra field and the comment): the flags at 8 (bit 0
;;;; encrypted [APPNOTE 4.4.4]), the method at 10 (0 stored, 8 deflated
;;;; [APPNOTE 4.4.5]), the CRC-32 at 16 [APPNOTE 4.4.7], the compressed size at
;;;; 20, the size at 24, the three lengths at 28, 30 and 32, the local header's
;;;; offset at 42. A local header (50 4B 03 04, 30 bytes): the name's and the
;;;; extra field's lengths at 26 and 28, the data after them. FFFFFFFFh in a
;;;; size or an offset, FFFFh in the count, are zip64's [APPNOTE 4.4.8, 4.4.16,
;;;; 4.4.22].

(in-package :sys.vita)

(defconstant +zip-end+ #x06054B50)
(defconstant +zip-entry+ #x02014B50)
(defconstant +zip-local+ #x04034B50)

(declaim (type u32 *vpk-written* *vpk-same*))
(defparameter *vpk-written* 0)
(defparameter *vpk-same* 0)

(defun vpk-read (h off n)
  "N bytes of the host file H at OFF into the staging area -> their address, 0 when they can't be read"
  (declare (type u32 h n) (type u64 off))
  (let ((buf (stage-alloc (max n 1))))
    (declare (type u32 buf))
    (if (or (= buf 0) (/= (host-file-read h off buf n) n)) 0 buf)))

(defun vpk-end (h size)
  "the end of central directory record of the zip H (SIZE bytes), its comment reaching the file's end -> its address
   in the staging area, 0 when there is none"
  (declare (type u32 h) (type u64 size))
  (let* ((n (wrap 32 (min size (+ 22 65535)))) (buf (if (>= n 22) (vpk-read h (- size n) n) 0)) (at 0))
    (declare (type u32 n buf at))
    (when (/= buf 0)
      (dotimes (k (- n 21))
        (let ((i (- n 22 k)))
          (when (and (= at 0) (= (mem-read 32 (+ buf i) :le) +zip-end+)
                     (= (+ i 22 (mem-read 16 (+ buf i 20) :le)) n))
            (setq at (+ buf i))))))
    at))

(defmacro ze16 (e o) `(mem-read 16 (+ ,e ,o) :le))
(defmacro ze32 (e o) `(mem-read 32 (+ ,e ,o) :le))
(defun vpk-entry-next (e) (declare (type u32 e)) (+ e 46 (ze16 e 28) (ze16 e 30) (ze16 e 32)))

(defun vpk-name-ok (name n)
  "1 when the member name at NAME (N bytes) stays in the game's folder: not empty nor absolute, no \"..\" part, no
   \":\" or \"\\\" or NUL"
  (declare (type u32 name n))
  (let ((ok (if (or (= n 0) (= (mem-read 8 name) 47)) 0 1)) (start 0))
    (declare (type u32 ok start))
    (dotimes (i (+ n 1))
      (let ((c (if (= i n) 47 (mem-read 8 (+ name i)))))
        (when (or (= c 58) (= c 92) (= c 0)) (setq ok 0))
        (when (= c 47)
          (when (and (= (- i start) 2) (= (mem-read 8 (+ name start)) 46) (= (mem-read 8 (+ name start 1)) 46))
            (setq ok 0))
          (setq start (+ i 1)))))
    ok))

(defun vpk-check (path len dir end count)
  "the COUNT central directory entries from DIR to END taken: names, flags, methods and sizes -> 1, or 0 with the
   first refusal said"
  (declare (type u32 path len dir end count))
  (let ((e dir) (ok 1))
    (declare (type u32 e ok))
    (dotimes (i count)
      (when (= ok 1)
        (cond ((or (> (+ e 46) end) (/= (ze32 e 0) +zip-entry+) (> (vpk-entry-next e) end))
               (say 0 "vita: " (text path len) ": its central directory's entry " (udec i) " of " (udec count)
                    " is cut short or has no entry's signature: not a zip")
               (setq ok 0))
              (t
               (let ((name (+ e 46)) (n (ze16 e 28)) (method (ze16 e 10)))
                 (declare (type u32 name n method))
                 (cond ((= (logand (ze16 e 8) 1) 1)
                        (say 0 "vita: " (text path len) ": member " (text name n) " is encrypted, which an installer reads not")
                        (setq ok 0))
                       ((not (or (= method 0) (= method 8)))
                        (say 0 "vita: " (text path len) ": member " (text name n) " is stored with method " (udec method)
                             ": only 0 (stored) and 8 (deflated) are read")
                        (setq ok 0))
                       ((or (= (ze32 e 20) #xFFFFFFFF) (= (ze32 e 24) #xFFFFFFFF) (= (ze32 e 42) #xFFFFFFFF))
                        (say 0 "vita: " (text path len) ": member " (text name n) " has zip64's sizes, which are not read")
                        (setq ok 0))
                       ((= (vpk-name-ok name n) 0)
                        (say 0 "vita: " (text path len) ": member " (text name n)
                             " names a file outside the game's folder")
                        (setq ok 0))
                       ((and (= method 0) (/= (ze32 e 20) (ze32 e 24)))
                        (say 0 "vita: " (text path len) ": member " (text name n) " is stored with " (udec (ze32 e 20))
                             " bytes for a size of " (udec (ze32 e 24)))
                        (setq ok 0))
                       (t (setq e (vpk-entry-next e)))))))))
    ok))

(defun vpk-data (path len h e)
  "the bytes of the member whose central directory entry is E, from the VPK H, in the staging area -> their address
   (inflated, their CRC-32 checked), or 0 with why said"
  (declare (type u32 path len h e))
  (let* ((name (+ e 46)) (n (ze16 e 28)) (csize (ze32 e 20)) (usize (ze32 e 24)) (off (ze32 e 42))
         (local (vpk-read h off 30)))
    (declare (type u32 name n csize usize off local))
    (if (or (= local 0) (/= (ze32 local 0) +zip-local+))
        (progn (say 0 "vita: " (text path len) ": member " (text name n) "'s local header at " (udec off)
                    " can't be read or has no signature")
               0)
        (let ((raw (vpk-read h (+ off 30 (ze16 local 26) (ze16 local 28)) csize)))
          (declare (type u32 raw))
          (cond ((= raw 0)
                 (say 0 "vita: " (text path len) ": member " (text name n) "'s " (udec csize)
                      " bytes can't be read into the staging area")
                 0)
                ((= (ze16 e 10) 0)
                 (if (= (crc32 raw usize) (ze32 e 16)) raw (vpk-say-crc path len name n raw usize (ze32 e 16))))
                (t
                 (let* ((out (stage-alloc (max usize 1))) (r (if (= out 0) fmt-e-space (inflate raw csize out usize))))
                   (declare (type u32 out) (type (signed-byte 64) r))
                   (cond ((= r fmt-e-space)
                          (say 0 "vita: " (text path len) ": member " (text name n) " inflates to more than the "
                               (udec usize) " bytes its entry gives (" (udec csize) " compressed)")
                          0)
                         ((< r 0)
                          (say 0 "vita: " (text path len) ": member " (text name n) "'s " (udec csize)
                               " bytes are no DEFLATE stream (inflate's error " (dec r) ")")
                          0)
                         ((/= r usize)
                          (say 0 "vita: " (text path len) ": member " (text name n) " inflates to " (udec r)
                               " bytes, not the " (udec usize) " its entry gives (" (udec csize) " compressed)")
                          0)
                         ((= (crc32 out usize) (ze32 e 16)) out)
                         (t (vpk-say-crc path len name n out usize (ze32 e 16)))))))))))

(defun vpk-say-crc (path len name n data size want)
  (declare (type u32 path len name n data size want))
  (say 0 "vita: " (text path len) ": member " (text name n) "'s CRC-32 is " (hex (crc32 data size) 8)
       ", its entry gives " (hex want 8))
  0)

(defun vpk-same-p (dest dn size crc)
  "1 when the platform's file DEST (DN bytes) has SIZE bytes whose CRC-32 is CRC"
  (declare (type u32 dest dn size crc))
  (let ((top *stage-top*) (r 0))
    (declare (type u32 top r))
    (when (= (host-fs-stat dest dn) size)
      (let ((h (host-fs-open dest dn 0)))
        (when (>= h 0)
          (let ((buf (stage-alloc (max size 1))))
            (declare (type u32 buf))
            (when (and (/= buf 0) (= (host-fs-read h buf size) size) (= (crc32 buf size) crc)) (setq r 1)))
          (host-fs-close h))))
    (setq *stage-top* top)
    r))

(defun vpk-member-write (path len h e folder fn)
  "the member of central directory entry E written below the platform's FOLDER (FN bytes) -> 1, or 0 said"
  (declare (type u32 path len h e folder fn))
  (let* ((top *stage-top*) (name (+ e 46)) (n (ze16 e 28)) (dest (stage-alloc (+ fn n 2))) (dn (+ fn 1 n)) (r 1))
    (declare (type u32 top name n dest dn r))
    (guest-move dest folder fn)
    (mem-write 8 (+ dest fn) 47)
    (guest-move (+ dest fn 1) name n)
    (cond ((= (mem-read 8 (+ name n -1)) 47) (fs-mkdirs dest dn))
          ((= (vpk-same-p dest dn (ze32 e 24) (ze32 e 16)) 1) (setq *vpk-same* (+ *vpk-same* 1)))
          (t
           (let ((data (vpk-data path len h e)))
             (declare (type u32 data))
             (if (= data 0)
                 (setq r 0)
                 (progn
                   (fs-mkdirs dest dn)
                   (let* ((f (host-fs-open dest dn +host-fs-create+))
                          (w (if (< f 0) 0 (host-fs-write f data (ze32 e 24)))))
                     (declare (type (signed-byte 64) w))
                     (cond ((< f 0)
                            (say 0 "vita: " (text path len) ": member " (text name n) "'s file " (text dest dn)
                                 " can't be made (error " (dec f) ")")
                            (setq r 0))
                           ((/= w (ze32 e 24))
                            (say 0 "vita: " (text path len) ": member " (text name n) ": " (dec w) " of its "
                                 (udec (ze32 e 24)) " bytes written to " (text dest dn))
                            (setq r 0))
                           (t (setq *vpk-written* (+ *vpk-written* 1))))
                     (when (>= f 0) (host-fs-close f))))))))
    (setq *stage-top* top)
    r))

(defun title-id-p (at n)
  "1 when the N bytes at AT are a title ID: four capital letters and five digits"
  (declare (type u32 at n))
  (let ((ok (if (= n 9) 1 0)))
    (declare (type u32 ok))
    (dotimes (i (min n 9))
      (let ((c (mem-read 8 (+ at i))))
        (unless (if (< i 4) (<= 65 c 90) (<= 48 c 57)) (setq ok 0))))
    ok))

(defun vpk-install (path len out)
  "the VPK named by the LEN bytes at PATH installed into the platform's ux0:app/<title ID> -> the folder's path's
   length, the path at OUT (64 bytes), or a negative error said"
  (declare (type u32 path len out))
  (let ((h (host-file-open path len)) (r fmt-e-format))
    (declare (type (signed-byte 32) r))
    (if (< h 0)
        (progn (say 0 "vita: " (text path len) " can't be opened") fmt-e-io)
        (let* ((size (wrap 64 (max 0 (host-file-size h)))) (end (vpk-end h size)))
          (declare (type u64 size) (type u32 end))
          (if (= end 0)
              (say 0 "vita: " (text path len) " has no zip's end record in its last " (udec (min size 65557))
                   " bytes: not a VPK")
              (let* ((count (ze16 end 10)) (dsize (ze32 end 12)) (doff (ze32 end 16))
                     (dir (if (or (= count #xFFFF) (= doff #xFFFFFFFF)) 0 (vpk-read h doff dsize))))
                (declare (type u32 count dsize doff dir))
                (cond ((or (= count #xFFFF) (= doff #xFFFFFFFF))
                       (say 0 "vita: " (text path len) " is a zip64 archive, which is not read"))
                      ((= dir 0)
                       (say 0 "vita: " (text path len) "'s central directory (" (udec dsize) " bytes at " (udec doff)
                            ") can't be read"))
                      ((= (vpk-check path len dir (+ dir dsize) count) 1)
                       (setq r (vpk-install-checked path len h dir count out))))))
          (host-file-close h)
          r))))

(defun vpk-install-checked (path len h dir count out)
  "the checked entries' title ID from sce_sys/param.sfo, then each member written -> as VPK-INSTALL"
  (declare (type u32 path len h dir count out))
  (let ((e dir) (sfo 0) (r fmt-e-format))
    (declare (type u32 e sfo) (type (signed-byte 32) r))
    (dotimes (i count)
      (when (and (= sfo 0) (= (ze16 e 28) 17) (bytes= (+ e 46) "sce_sys/param.sfo")) (setq sfo e))
      (setq e (vpk-entry-next e)))
    (let* ((top *stage-top*) (data (if (= sfo 0) 0 (vpk-data path len h sfo))))
      (declare (type u32 top data))
      (cond ((= sfo 0) (say 0 "vita: " (text path len) " has no sce_sys/param.sfo: no title ID names its folder"))
            ((= data 0))
            ((= (sfo-title-at data (ze32 sfo 24)) 0)
             (say 0 "vita: " (text path len) "'s sce_sys/param.sfo has no TITLE_ID"))
            ((= (title-id-p +game-title+ *game-title-len*) 0)
             (say 0 "vita: " (text path len) "'s TITLE_ID is \"" (text +game-title+ *game-title-len*)
                  "\": not four capital letters and five digits, so it names no folder of ux0:app"))
            (t
             (setq *stage-top* top)
             (let ((fn (+ (put-literal out "/vita/ux0/app/") *game-title-len*)) (ok 1))
               (declare (type u32 fn ok))
               (guest-move (+ out 14) +game-title+ *game-title-len*)
               (setq *vpk-written* 0 *vpk-same* 0 e dir)
               (dotimes (i count)
                 (when (= ok 1)
                   (setq ok (vpk-member-write path len h e out fn) e (vpk-entry-next e))))
               (when (= ok 1)
                 (say 1 "vita: " (text path len) " installed into ux0:app/" (text +game-title+ *game-title-len*) ": "
                      (udec count) " members, " (udec *vpk-written*) " files written, " (udec *vpk-same*)
                      " there already as the VPK has them")
                 (setq r fn)))))
      r)))

(defun vpk-p (path len)
  "1 when the host file named by the LEN bytes at PATH begins as a zip does, with a local header (a VPK), 0 for
   anything else (a folder)"
  (declare (type u32 path len))
  (let ((h (host-file-open path len)) (r 0))
    (declare (type u32 r))
    (when (>= h 0)
      (let ((top *stage-top*) (b (stage-alloc 4)))
        (declare (type u32 top b))
        (when (and (/= b 0) (= (host-file-read h 0 b 4) 4) (= (mem-read 32 b :le) +zip-local+)) (setq r 1))
        (setq *stage-top* top))
      (host-file-close h))
    r))
