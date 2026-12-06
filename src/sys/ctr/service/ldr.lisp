;;;; ldr.lisp - ldr:ro, the loader of a game's CRO modules: its static module (CRS) first, then each CRO.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A port of ScarletNX's src/3ds/services/ldr.c [SCARLETNX], itself Azahar's
;;;; service/ldr_ro/ldr_ro.cpp [AZAHAR] (unverified on a console); the
;;;; modules' format and work are cro.lisp's.
;;;;
;;;;   * Initialize(the CRS's buffer, size, address; this process): the CRS
;;;;     checked, its buffer's pages shown at the address (from 00100000h to
;;;;     04000000h, free; the buffer the heap's or the program's data, the
;;;;     loader's no other), rebased, both read-only.
;;;;   * LoadCRO (4) and LoadCRO_New (9) (buffer, address, size, .data, 0, its
;;;;     size, .bss and its size, auto-link, fix level, the CRR's address; this
;;;;     process) [AZAHAR ldr_ro.cpp]: the CRO
;;;;     checked, shown at its address, rebased, linked to the chain, .data
;;;;     copied to its place (LoadCRO_New: imports land in .data's image
;;;;     first), registered, fixed (the tables past the level dropped), its
;;;;     code executable; the size it keeps is the answer, the rest of the
;;;;     range unmapped. UnloadCRO undoes it; LinkCRO and UnlinkCRO link it
;;;;     again or not; Shutdown lets the CRS go once no CRO is loaded.
;;;;   * The hash lists (LoadCRR, UnloadCRR) are taken with nothing checked, as
;;;;     the reference does.
;;;;   * A step that fails puts every word it changed back (cro.lisp's journal)
;;;;     and answers InvalidImage (D8601803) or InvalidMemory (D8A12C08), said.
;;;;
;;;; Each body reads the request before it writes the reply over it.

(in-package :sys.ctr.hle)

(defctr-interface "xspe::ctr::ldr" :services ("ldr:ro") :commands ())

(defconstant +ro-not-initialized+ #xD9612FF8)
(defconstant +ro-already-initialized+ #xD9612FF9)
(defconstant +ro-invalid-image+ #xD8601803)
(defconstant +ro-not-loaded+ #xD8A12C0D)
(defconstant +ro-invalid-memory+ #xD8A12C08)

(defun ldr-reply (result fixed)
  "the reply: the result, and for a load (4, 9) the size the module keeps"
  (declare (type u32 result fixed))
  (let ((loads (or (= *ipc-cmd* 4) (= *ipc-cmd* 9))))
    (out 0 (logior (ash *ipc-cmd* 16) (ash (if loads 2 1) 6)))
    (out 1 result)
    (when loads (out 2 (if (= result 0) fixed 0))))
  nil)

(defun ldr-process-p (normal)
  "T when the request's translated words after its NORMAL ones are one copied handle to this process; else the
   reply refuses it (InvalidHandle)"
  (declare (type u32 normal))
  (if (and (= (in (+ normal 1)) 0) (= (handle-obj (in (+ normal 2))) *process-obj*))
      t
      (progn (ldr-reply +r-invalid-handle+ 0) nil)))

(defun ldr-overlap-p (a asize b bsize)
  (declare (type u32 a asize b bsize))
  (and (> asize 0) (> bsize 0) (< a (+ b bsize)) (< b (+ a asize))))

(defun ldr-held-p (address size)
  "T when [ADDRESS, ADDRESS + SIZE) touches a module ldr:ro holds or its buffer, .data or .bss"
  (declare (type u32 address size))
  (or (ldr-overlap-p address size *ldr-crs* *ldr-crs-size*) (ldr-overlap-p address size *ldr-buffer* *ldr-crs-size*)
      (let ((r nil))
        (dotimes (i *ldr-count*)
          (when (or (ldr-overlap-p address size (aref *ldr-address* i) (aref *ldr-size* i))
                    (ldr-overlap-p address size (aref *ldr-buf* i) (aref *ldr-size* i))
                    (ldr-overlap-p address size (aref *ldr-data* i) (aref *ldr-data-size* i))
                    (ldr-overlap-p address size (aref *ldr-bss* i) (aref *ldr-bss-size* i)))
            (setq r t)))
        r)))

(defun ldr-private-p (address size)
  "T when [ADDRESS, ADDRESS + SIZE) is the process's own: the heap's or its program's data and bss, mapped,
   no module's"
  (declare (type u32 address size))
  (or (= size 0)
      (let* ((d (aref *seg-addr* 2)) (d-end (+ d (* +page+ (aref *seg-pages* 2)))))
        (and (not (ldr-held-p address size)) (ctr-range-mapped-p address size)
             (or (heap-private-p address size) (and (>= address d) (<= (+ address size) d-end)))))))

(defun ldr-map (target source size)
  "SOURCE's pages shown at TARGET (SIZE bytes, page-aligned, from 00100000h to 04000000h, free) -> T"
  (declare (type u32 target source size))
  (and (> size 0) (= (logand (logior target source size) #xFFF) 0) (>= target #x00100000)
       (<= (+ target size) #x04000000) (ctr-range-free-p target size) (ldr-private-p source size)
       (= (ctr-mirror target source size) 1)
       (progn (ctr-map target size +ms-code+ (logior +perm-r+ +perm-w+)) (cpu-code-changed) t)))

(defun ldr-unmap (target size)
  "TARGET's pages (SIZE bytes) shown no more; code translated from them is dropped"
  (declare (type u32 target size))
  (ctr-unmirror target size)
  (ctr-unmap target size)
  (cpu-code-changed)
  nil)

(defun ldr-initialize ()
  (let ((buffer (in 1)) (size (in 2)) (address (in 3)))
    (declare (type u32 buffer size address))
    (when (ldr-process-p 3)
      (cond ((/= *ldr-crs* 0) (ldr-reply +ro-already-initialized+ 0))
            ((not (cro-validate buffer size 1))
             (say 0 "ctr: ldr:ro: the CRS at " (hex buffer 8) " (" (hex size 8) " bytes) does not hold together: refused")
             (ldr-reply +ro-invalid-image+ 0))
            ((not (ldr-map address buffer size))
             (say 0 "ctr: ldr:ro: the CRS cannot be shown at " (hex address 8) ": refused (InvalidMemory)")
             (ldr-reply +ro-invalid-memory+ 0))
            (t (cro-begin address size buffer)
               (let ((ok (cro-rebase-crs address size)))
                 (if (cro-finish ok)
                     (progn (ctr-protect address size +perm-r+) (ctr-protect buffer size +perm-r+)
                            (setq *ldr-crs* address *ldr-crs-size* size *ldr-buffer* buffer)
                            (ldr-reply +ok+ 0))
                     (progn (ldr-unmap address size)
                            (say 0 "ctr: ldr:ro: the CRS at " (hex address 8) " does not rebase: refused")
                            (ldr-reply +ro-invalid-image+ 0))))))))
  nil)

(defun ldr-load (new)
  "LoadCRO (NEW 0) and LoadCRO_New (1)"
  (declare (type u32 new))
  (let ((buffer (in 1)) (address (in 2)) (size (in 3)) (data (in 4)) (reserved (in 5)) (data-size (in 6))
        (bss (in 7)) (bss-size (in 8)) (auto (in 9)) (fix (in 10)))
    (declare (type u32 buffer address size data reserved data-size bss bss-size auto fix))
    (when (ldr-process-p 11)
      (cond ((= *ldr-crs* 0) (ldr-reply +ro-not-initialized+ 0))
            ((or (/= reserved 0) (> auto 1) (> fix 3) (not (cro-validate buffer size 0)))
             (say 0 "ctr: ldr:ro: the CRO at " (hex buffer 8) " (" (hex size 8) " bytes, fix " (udec fix)
                  ") does not hold together: refused")
             (ldr-reply +ro-invalid-image+ 0))
            ((or (> (cro-f buffer +f-data-size+) data-size) (not (ldr-private-p data data-size))
                 (not (ldr-private-p bss bss-size)) (ldr-overlap-p data data-size bss bss-size)
                 (ldr-overlap-p buffer size data data-size) (ldr-overlap-p buffer size bss bss-size)
                 (ldr-overlap-p address size data data-size) (ldr-overlap-p address size bss bss-size)
                 (>= *ldr-count* 32) (not (ldr-map address buffer size)))
             (say 0 "ctr: ldr:ro: the CRO's ranges (at " (hex address 8) ", .data " (hex data 8) ", .bss " (hex bss 8)
                  ") are not the process's to give, or 32 CROs are loaded: refused (InvalidMemory)")
             (ldr-reply +ro-invalid-memory+ 0))
            (t (cro-begin address size buffer)
               (let* ((data-off (cro-f address +f-data-offset+)) (data-bytes (cro-f address +f-data-size+)) (fixed 0)
                      (ok (and (cro-zero bss bss-size)
                               (cro-rebase address size data data-size bss bss-size *ldr-crs*)
                               (cro-link-load address *ldr-crs* new)
                               (cro-copy data (+ address data-off) data-bytes))))
                 (declare (type u32 data-off data-bytes fixed))
                 (when ok
                   (cro-register address *ldr-crs* auto)
                   (setq fixed (cro-fix address fix))
                   (setq ok (and (> fixed 0) (<= fixed size) (cro-good-p))))
                 (if (cro-finish ok)
                     (progn
                       (ctr-protect address fixed +perm-r+)
                       (cro-code address)
                       (unless (= *cro-out2* 0) (ctr-protect *cro-out1* *cro-out2* (logior +perm-r+ +perm-x+)))
                       (ctr-protect buffer fixed +perm-r+)
                       (when (< fixed size) (ldr-unmap (+ address fixed) (- size fixed)))
                       (let ((i *ldr-count*))
                         (setf (aref *ldr-address* i) address (aref *ldr-buf* i) buffer (aref *ldr-size* i) fixed
                               (aref *ldr-data* i) data (aref *ldr-data-size* i) data-size (aref *ldr-bss* i) bss
                               (aref *ldr-bss-size* i) bss-size)
                         (setq *ldr-count* (+ i 1)))
                       (ldr-reply +ok+ fixed))
                     (progn (ldr-unmap address size)
                            (say 0 "ctr: ldr:ro: the CRO at " (hex address 8) " does not rebase or link: refused")
                            (ldr-reply +ro-invalid-image+ 0))))))))
  nil)

(defun ldr-find (address)
  "the loaded CRO at ADDRESS -> its place, 32 for none"
  (declare (type u32 address))
  (let ((r 32))
    (declare (type u32 r))
    (dotimes (i *ldr-count*) (when (= (aref *ldr-address* i) address) (setq r i)))
    r))

(defun ldr-unload ()
  (let* ((address (in 1)) (zero (in 2)) (buffer (in 3)) (i (ldr-find address)))
    (declare (type u32 address zero buffer i))
    (when (ldr-process-p 3)
      (if (or (= *ldr-crs* 0) (= i 32) (/= zero 0) (/= (aref *ldr-buf* i) buffer))
          (ldr-reply +ro-not-loaded+ 0)
          (let ((size (aref *ldr-size* i)))
            (declare (type u32 size))
            (cro-begin address size buffer)
            (cro-unregister address *ldr-crs*)
            (if (cro-finish (and (cro-unlink address *ldr-crs*) (cro-unrebase address 0)))
                (progn (ctr-protect buffer size (logior +perm-r+ +perm-w+))
                       (ldr-unmap address size)
                       (loop while (< (+ i 1) *ldr-count*)
                             do (setf (aref *ldr-address* i) (aref *ldr-address* (+ i 1)) (aref *ldr-buf* i) (aref *ldr-buf* (+ i 1))
                                      (aref *ldr-size* i) (aref *ldr-size* (+ i 1)) (aref *ldr-data* i) (aref *ldr-data* (+ i 1))
                                      (aref *ldr-data-size* i) (aref *ldr-data-size* (+ i 1)) (aref *ldr-bss* i) (aref *ldr-bss* (+ i 1))
                                      (aref *ldr-bss-size* i) (aref *ldr-bss-size* (+ i 1)))
                                (setq i (+ i 1)))
                       (setq *ldr-count* (- *ldr-count* 1))
                       (ldr-reply +ok+ 0))
                (ldr-reply +ro-invalid-image+ 0))))))
  nil)

(defun ldr-link (link)
  "LinkCRO (LINK 1) and UnlinkCRO (0) of the CRO at word 1"
  (declare (type u32 link))
  (let* ((address (in 1)) (i (ldr-find address)))
    (declare (type u32 address i))
    (when (ldr-process-p 1)
      (if (or (= *ldr-crs* 0) (= i 32))
          (ldr-reply +ro-not-loaded+ 0)
          (progn (cro-begin address (aref *ldr-size* i) (aref *ldr-buf* i))
                 (ldr-reply (if (cro-finish (if (= link 1) (cro-link address *ldr-crs*) (cro-unlink address *ldr-crs*)))
                                +ok+ +ro-invalid-image+)
                            0)))))
  nil)

(defun ldr-shutdown ()
  (let ((buffer (in 1)))
    (declare (type u32 buffer))
    (when (ldr-process-p 1)
      (cond ((= *ldr-crs* 0) (ldr-reply +ro-not-initialized+ 0))
            ((or (> *ldr-count* 0) (/= buffer *ldr-buffer*)) (ldr-reply +ro-invalid-memory+ 0))
            (t (cro-begin *ldr-crs* *ldr-crs-size* *ldr-buffer*)
               (if (cro-finish (cro-unrebase *ldr-crs* 1))
                   (progn (ctr-protect *ldr-buffer* *ldr-crs-size* (logior +perm-r+ +perm-w+))
                          (ldr-unmap *ldr-crs* *ldr-crs-size*)
                          (setq *ldr-crs* 0 *ldr-crs-size* 0 *ldr-buffer* 0)
                          (ldr-reply +ok+ 0))
                   (ldr-reply +ro-invalid-image+ 0))))))
  nil)

(defun ldr-run ()
  (case *ipc-cmd*
    (1 (ldr-initialize))
    (2 (when (ldr-process-p 2) (ldr-reply +ok+ 0)))     ; LoadCRR: no hash checked
    (3 (when (ldr-process-p 1) (ldr-reply +ok+ 0)))     ; UnloadCRR
    (4 (ldr-load 0))
    (5 (ldr-unload))
    (6 (ldr-link 1))
    (7 (ldr-link 0))
    (8 (ldr-shutdown))
    (9 (ldr-load 1))
    (t (ipc-unknown (iface-of "xspe::ctr::ldr") *ipc-cmd*)))
  nil)

(defun ipc-ldr () (ldr-run))
(eval-when (:compile-toplevel :load-toplevel :execute)
  (dolist (c '(1 2 3 4 5 6 7 8 9)) (ctr-body-add "xspe::ctr::ldr" c 'ipc-ldr)))
