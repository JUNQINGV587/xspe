;;;; iso.lisp - PS3 disc images: ISO 9660, the region table and disc sector decryption.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A PS3 disc is ISO 9660 with 2048-byte sectors. Sectors 0 and 1 hold the
;;;; region table: a big-endian count N of plain regions, then from byte 8
;;;; the boundaries of the 2N-1 regions, which alternate plain, encrypted,
;;;; plain...: region i ends at the sector (u32 at 12 + 4i) - (i mod 2).
;;;; An encrypted sector is AES-128-CBC with the disc key and an IV of the
;;;; sector number (big-endian, in the last four bytes). A Redump image is
;;;; still encrypted (the key comes with it, as a .dkey); a decrypted image
;;;; keeps its region table but carries the encrypted regions in the clear.
;;;; As RPCS3 does, the two are told apart by the leading bytes of
;;;; PS3_GAME/LICDIR/LIC.DAT ("PS3LICDA") and PS3_GAME/USRDIR/EBOOT.BIN
;;;; ("SCE"), which lie in an encrypted region. Facts from RPCS3's
;;;; Loader/ISO.cpp; no code is taken from it.
;;;;
;;;; (iso-open h) reads the image open as host file H; (iso-lookup path len)
;;;; finds a file by its path (LEN guest bytes, '/'-separated, no leading
;;;; slash, no ";1") -> 0 with *ISO-FILE-LBA* and *ISO-FILE-SIZE* set;
;;;; (iso-read lba n ea) reads N bytes from sector LBA on (decrypted) to EA,
;;;; which must have room for the whole sectors.

(in-package :sys.ps3.loader)

(defconstant iso-sector 2048)
(defconstant iso-max-regions 255)

(declaim (type (signed-byte 32) *iso-handle*)
         (type u32 *iso-sectors* *iso-regions* *iso-root-lba* *iso-root-size*
               *iso-file-lba* *iso-file-size* *iso-key* *iso-buf* *iso-rec-size*)
         (type (unsigned-byte 1) *iso-crypt* *iso-file-dir*)
         (type (simple-array u32 (255)) *iso-region-end*))
(defparameter *iso-handle* -1)
(defparameter *iso-sectors* 0)
(defparameter *iso-regions* 0)         ; regions in the table (0: not a PS3 table)
(defparameter *iso-region-end* (make-array 255 :element-type '(unsigned-byte 32) :initial-element 0))
(defparameter *iso-crypt* 0)           ; 1: encrypted sectors are decrypted on reading
(defparameter *iso-key* 0)             ; the guest address of the disc key
(defparameter *iso-buf* 0)             ; a 4 KiB staging buffer
(defparameter *iso-root-lba* 0)
(defparameter *iso-root-size* 0)
(defparameter *iso-file-lba* 0)
(defparameter *iso-file-size* 0)
(defparameter *iso-file-dir* 0)        ; 1: what ISO-LOOKUP found is a directory
(defparameter *iso-rec-size* 0)        ; the size ISO-FIND-IN-DIR found (TODO: files of 4 GiB and more)

(defun iso-sector-encrypted (s)
  "T when sector S lies in an encrypted region"
  (declare (type u32 s))
  (let ((region 0))
    (declare (type u32 region))
    (loop while (and (< region *iso-regions*) (> s (aref *iso-region-end* region))) do
      (setq region (+ region 1)))
    (and (< region *iso-regions*) (logbitp 0 region))))

(defun iso-read-raw (lba n ea)
  "read N bytes from sector LBA on, as they lie on the image -> 0 or an error"
  (declare (type u32 lba n ea))
  (if (= (host-file-read *iso-handle* (* lba iso-sector) ea n) n) 0 ldr-e-io))

(defun iso-read (lba n ea)
  "read N bytes from sector LBA on to EA, decrypting encrypted sectors"
  (declare (type u32 lba n ea))
  (let ((sectors (ceiling n iso-sector)))
    (let ((r (iso-read-raw lba (* sectors iso-sector) ea)))
      (when (< r 0) (return-from iso-read r)))
    (when (= *iso-crypt* 1)
      (aes-set-key *iso-key* 128)
      (dotimes (i sectors)
        (when (iso-sector-encrypted (+ lba i))
          ;; CBC decrypts from the start: only the blocks up to byte N
          (aes-set-iv-sector (+ lba i))
          (aes-cbc-decrypt (+ ea (* i iso-sector))
                           (* 16 (ceiling (min iso-sector (- n (* i iso-sector))) 16))))))
    0))

;;; ---- directories ---------------------------------------------------------------------------

(defun iso-next-record (dir off size)
  "the offset of the record after the one at OFF in the directory at DIR
   (records do not cross sectors: a zero length is padding to the next
   sector), or SIZE"
  (declare (type u32 dir off size))
  (let ((at (+ off (mem-read 8 (+ dir off)))))
    (declare (type u32 at))
    (loop while (and (< at size) (= (mem-read 8 (+ dir at)) 0)) do
      (setq at (* iso-sector (+ 1 (floor at iso-sector)))))
    (min at size)))

(defun iso-extents-size (dir off size rec)
  "the size of the file whose first directory record REC (at OFF) says more
   extents follow (flag bit 7): the extents' sizes added up, as the
   following records give them; they must lie one after the other"
  (declare (type u32 dir off size rec))
  (let ((total (mem-read 32 (+ rec 14)))
        (next (+ (mem-read 32 (+ rec 6)) (ceiling (mem-read 32 (+ rec 14)) iso-sector)))
        (r rec) (at off))
    (declare (type u64 total) (type u32 next r at))
    (loop while (and (logbitp 7 (mem-read 8 (+ r 25))) (< (setq at (iso-next-record dir at size)) size)) do
      (setq r (+ dir at))
      (unless (= (mem-read 32 (+ r 6)) next)
        (say 1 "iso: the extents of a file are not contiguous; it is read as one"))
      (setq total (+ total (mem-read 32 (+ r 14)))
            next (+ (mem-read 32 (+ r 6)) (ceiling (mem-read 32 (+ r 14)) iso-sector))))
    (min total #xFFFFFFFF)))

(defun iso-find-in-dir (lba size name len)
  "the directory record of the LEN-byte NAME in the directory at LBA ->
   the record's guest address, or 0, with the file's size (all its
   extents) in *ISO-REC-SIZE*; the directory is read to staging"
  (declare (type u32 lba size name len))
  (let ((dir (stage-alloc (* iso-sector (ceiling size iso-sector)))) (off 0))
    (declare (type u32 off))
    (when (or (= dir 0) (< (iso-read lba size dir) 0)) (return-from iso-find-in-dir 0))
    (when (= (mem-read 8 dir) 0) (setq off (iso-next-record dir 0 size)))
    (loop while (< off size) do
      (let* ((rec (+ dir off)) (nlen (mem-read 8 (+ rec 32))) (n (+ rec 33)))
        (when (and (>= nlen len) (bytes-equal-ci n name len)
                   (or (= nlen len) (= (mem-read 8 (+ n len)) 59))) ; ";1"
          (setq *iso-rec-size* (if (logbitp 7 (mem-read 8 (+ rec 25)))
                                   (iso-extents-size dir off size rec)
                                   (mem-read 32 (+ rec 14))))
          (return-from iso-find-in-dir rec))
        (setq off (iso-next-record dir off size))))
    0))

(defun iso-lookup (path len)
  "find the file whose '/'-separated PATH is LEN guest bytes -> 0, with
   *ISO-FILE-LBA* and *ISO-FILE-SIZE*, or LDR-E-NOTFOUND"
  (declare (type u32 path len))
  (let ((lba *iso-root-lba*) (size *iso-root-size*) (start 0) (dir 1))
    (declare (type u32 lba size start) (type (unsigned-byte 1) dir))
    (loop while (< start len) do
      (let ((end start))
        (declare (type u32 end))
        (loop while (and (< end len) (/= (mem-read 8 (+ path end)) 47)) do (setq end (+ end 1)))
        (let ((rec (iso-find-in-dir lba size (+ path start) (- end start))))
          (when (= rec 0) (return-from iso-lookup ldr-e-notfound))
          (setq lba (mem-read 32 (+ rec 6)) size *iso-rec-size*
                dir (if (logbitp 1 (mem-read 8 (+ rec 25))) 1 0))
          (when (and (< end len) (not (logbitp 1 (mem-read 8 (+ rec 25)))))
            (return-from iso-lookup ldr-e-notfound)))
        (setq start (+ end 1))))
    (setq *iso-file-lba* lba *iso-file-size* size *iso-file-dir* dir)
    0))

;; (iso-lookup-literal "PS3_GAME/PARAM.SFO")
(defmacro iso-lookup-literal (path)
  `(let ((p *iso-buf*))
     (iso-lookup p (put-literal p ,path))))

;;; ---- opening ---------------------------------------------------------------------------------

;; T when the file PATH exists and starts in an encrypted region without
;; the MAGIC bytes in the clear: the image is still encrypted
(defmacro iso-magic-hidden (path magic)
  `(and (= (iso-lookup-literal ,path) 0)
        (iso-sector-encrypted *iso-file-lba*)
        (= (iso-read-raw *iso-file-lba* iso-sector *iso-buf*) 0)
        (not (bytes= *iso-buf* ,magic))))

;; T when the key decrypts PATH's first sector to MAGIC (or PATH is absent)
(defmacro iso-magic-decrypts (path magic)
  `(or (/= (iso-lookup-literal ,path) 0)
       (and (= (iso-read *iso-file-lba* 16 *iso-buf*) 0)
            (bytes= *iso-buf* ,magic))))

(defun iso-read-regions ()
  (let ((n (mem-read 32 *iso-buf*)))
    (setq *iso-regions* 0)
    (when (and (>= n 1) (<= n 127))
      (setq *iso-regions* (- (* 2 n) 1))
      (dotimes (i *iso-regions*)
        (setf (aref *iso-region-end* i)
              (wrap 32 (- (mem-read 32 (+ *iso-buf* 12 (* 4 i))) (mod i 2))))))))

(defun iso-open (h)
  "read the disc image open as host file H -> 0 or an error (LDR-E-NOKEY:
   the image is encrypted and the user gave no disc key)"
  (declare (type s32 h))
  (setq *iso-handle* h *iso-crypt* 0
        *iso-sectors* (floor (max 0 (host-file-size h)) iso-sector)
        *iso-buf* (stage-alloc 4096)
        *iso-key* (stage-alloc 16))
  (when (< *iso-sectors* 18) (return-from iso-open ldr-e-format))
  (when (< (iso-read-raw 0 4096 *iso-buf*) 0) (return-from iso-open ldr-e-io))
  (iso-read-regions)
  ;; the primary volume descriptor: its root directory record at 156
  (when (< (iso-read-raw 16 iso-sector *iso-buf*) 0) (return-from iso-open ldr-e-io))
  (unless (and (= (mem-read 8 *iso-buf*) 1) (bytes= (+ *iso-buf* 1) "CD001"))
    (return-from iso-open ldr-e-format))
  (setq *iso-root-lba* (mem-read 32 (+ *iso-buf* 156 6))
        *iso-root-size* (mem-read 32 (+ *iso-buf* 156 14)))
  (let ((n 32))
    (declare (type u32 n))
    (loop while (and (> n 0) (= (mem-read 8 (+ *iso-buf* 40 n -1)) 32)) do (setq n (- n 1)))
    (say 1 "iso: " (udec *iso-sectors*) " sectors, " (dec *iso-regions*) " regions, volume "
         (text (+ *iso-buf* 40) n)))
  (when (> *iso-regions* 1)
    (if (or (iso-magic-hidden "PS3_GAME/LICDIR/LIC.DAT" "PS3LICDA")
            (iso-magic-hidden "PS3_GAME/USRDIR/EBOOT.BIN" "SCE"))
        (progn
          (say 1 "iso: the image is encrypted")
          (when (/= (host-disc-key *iso-key*) 0)
            (say 1 "iso: no disc key given (a .dkey for this image is needed)")
            (return-from iso-open ldr-e-nokey))
          (setq *iso-crypt* 1)
          (unless (and (iso-magic-decrypts "PS3_GAME/LICDIR/LIC.DAT" "PS3LICDA")
                       (iso-magic-decrypts "PS3_GAME/USRDIR/EBOOT.BIN" "SCE"))
            (say 1 "iso: the disc key does not decrypt this image")
            (return-from iso-open ldr-e-decrypt))
          (say 1 "iso: decrypting with the disc key"))
        (say 1 "iso: the image is decrypted already")))
  0)

;;; ---- /dev_bdvd ------------------------------------------------------------------------------
;;; The HLE's disc interface (src/sys/ps3/lv2/fs.lisp), over the image the game
;;; booted from, which stays open. Directory reads use staging above its
;;; current top, given back after each lookup.

(defun disc-lookup (path len)
  (declare (type u32 path len))
  (if (< *iso-handle* 0)
      disc-none
      (let ((mark *stage-top*))
        (let ((r (iso-lookup path len)))
          (setq *stage-top* mark)
          (if (< r 0)
              disc-not-found
              (progn (setq *disc-lba* *iso-file-lba* *disc-size* *iso-file-size* *disc-dir* *iso-file-dir*)
                     0))))))

(defun disc-read (lba off n ea)
  "N bytes at byte OFF of the file at sector LBA to EA: partial sectors
   through *ISO-BUF*, whole ones straight to EA"
  (declare (type u32 lba ea) (type u64 off n))
  (let ((done 0))
    (declare (type u64 done))
    (loop while (< done n) do
      (let* ((at (+ off done))
             (sector (+ lba (floor at iso-sector)))
             (in (mod at iso-sector))
             (left (- n done)))
        (if (and (= in 0) (>= left iso-sector))
            (let ((whole (* iso-sector (floor (min left #x100000) iso-sector))))
              (when (< (iso-read sector whole (+ ea done)) 0) (return-from disc-read -1))
              (setq done (+ done whole)))
            (let ((k (min left (- iso-sector in))))
              (when (< (iso-read sector iso-sector *iso-buf*) 0) (return-from disc-read -1))
              (guest-move (+ ea done) (+ *iso-buf* in) k)
              (setq done (+ done k))))))
    done))
