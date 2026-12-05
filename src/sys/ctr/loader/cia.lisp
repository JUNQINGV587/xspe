;;;; cia.lisp - the containers of a 3DS program: a CIA's content 0, an NCSD's partition 0, an NCCH, a 3DSX.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (ctr-load-image path len): the image the LEN bytes at PATH name (a host
;;;; path), told by its bytes:
;;;;
;;;;   * a CIA (.cia) [3DBREW "CIA", "Title metadata"; SCARLETNX
;;;;     src/3ds/loader/cia.c]: a header of #x2020 bytes (its size, the type
;;;;     and version 0, then the sizes of the certificate chain, the ticket,
;;;;     the TMD and the meta at 8, #xC, #x10, #x14, the contents' at #x18,
;;;;     the bitmap of the contents it holds at #x20); the sections follow
;;;;     from #x2040, each at a multiple of 64. The certificates and the
;;;;     ticket are skipped (no signature is checked). The TMD gives the
;;;;     contents (big-endian): after its signature, the title ID at #x4C,
;;;;     the content count at #x9E, the chunk records (#x30 bytes: ID, index,
;;;;     type, size) at #x9C4. The contents lie in record order; content 0
;;;;     is the program's NCCH. A content whose type has bit 0 (encrypted) is
;;;;     refused by name: its title key is a later round.
;;;;   * an NCSD (.3ds, .cci) [3DBREW "NCSD"]: "NCSD" at #x100, the partition
;;;;     table (offset and size in media units, 8 entries) at #x120; partition
;;;;     0 is the program's NCCH.
;;;;   * an NCCH (.cxi): ncch.lisp.
;;;;   * a 3DSX, homebrew's executable [3DBREW "3DSX Format"]: "3DSX", the
;;;;     header's and the relocation headers' sizes, the code, rodata and data
;;;;     (BSS included) and BSS sizes from #x10; an extended header (from #x20)
;;;;     gives the SMDH's and the RomFS's offsets. Then a relocation header
;;;;     for each segment (absolute, relative counts), the segments' bytes, and
;;;;     the relocations. The segments go from #x00100000, each at a page
;;;;     after the one before; a relocation's word is an offset in that
;;;;     layout: an absolute one becomes its address, a relative one its
;;;;     address less the patched word's. A 3DSX runs as the homebrew
;;;;     launcher would start it with no argument list (its service list
;;;;     pointer 0: it asks srv: for each service) (unverified).
;;;;
;;;; The file stays open: fs:USER reads the RomFS where it lies.

(in-package :sys.ctr)

(defun align64 (x) (declare (type u64 x)) (* 64 (ceiling x 64)))

(defun tmd-body (sig)
  "the offset of a signed record's body after its signature of type SIG: the signature, then padding to 64
   [3DBREW \"Certificates\"]"
  (declare (type u32 sig))
  (case sig
    ((#x10000 #x10003) (+ 4 #x200 #x3C))
    ((#x10001 #x10004) (+ 4 #x100 #x3C))
    ((#x10002 #x10005) (+ 4 #x3C #x40))
    (t 0)))

(defun cia-load ()
  "the CIA's content 0 -> FMT-OK or an error"
  (let ((h (stage-read 0 #x2040)))
    (if (or (= h 0) (/= (rd32 h) #x2020) (/= (rd16 (+ h 4)) 0) (/= (rd16 (+ h 6)) 0))
        (progn (say 0 "ctr: not a CIA of type and version 0") fmt-e-format)
        (let* ((cert (rd32 (+ h 8))) (ticket (rd32 (+ h 12))) (tmd-size (rd32 (+ h 16)))
               (ticket-at (align64 (+ #x2040 cert))) (tmd-at (align64 (+ ticket-at ticket)))
               (content-at (align64 (+ tmd-at tmd-size)))
               (tmd (if (> tmd-size #x100000) 0 (stage-read tmd-at tmd-size)))
               (body (if (= tmd 0) 0 (tmd-body (be32 tmd)))))
          (declare (type u64 ticket-at tmd-at content-at) (type u32 cert ticket tmd-size tmd body))
          (if (or (= body 0) (> (+ body #x9C4) tmd-size))
              (progn (say 0 "ctr: the CIA's TMD is not one this loader reads") fmt-e-format)
              (let ((count (be16 (+ tmd body #x9E))) (at content-at) (boot 0) (boot-size 0) (r fmt-e-format))
                (declare (type u32 count) (type u64 at boot boot-size) (type s32 r))
                (setq *title-id* (be64 (+ tmd body #x4C)))
                (dotimes (i count)
                  (let* ((c (+ tmd body #x9C4 (* i #x30))) (index (be16 (+ c 4))) (type (be16 (+ c 6)))
                         (size (be64 (+ c 8))))
                    (declare (type u32 c index type) (type u64 size))
                    (when (and (< (+ body #x9C4 (* (+ i 1) #x30)) (+ tmd-size 1)) (< index #x10000)
                               (logbitp (- 7 (logand index 7)) (rd8 (+ h #x20 (ash index -3)))))
                      (when (= index 0)
                        (setq boot at boot-size size r (if (logbitp 0 type) fmt-e-nokey fmt-ok)))
                      (setq at (+ at size)))))
                (cond ((= r fmt-e-nokey)
                       (say 0 "ctr: the CIA's content 0 is encrypted: title keys are not described yet, a"
                            " decrypted CIA runs")
                       r)
                      ((/= r fmt-ok) (say 0 "ctr: the CIA has no content 0") r)
                      (t (say 1 "ctr: CIA title " (hex *title-id* 16) ", " (udec count) " contents, content 0 at "
                              (hex boot 1) " (" (udec boot-size) " bytes)")
                         (ncch-load boot boot-size)))))))))

(defun ncsd-load ()
  "the NCSD's partition 0 -> FMT-OK or an error"
  (let ((h (stage-read 0 #x200)))
    (if (= h 0)
        fmt-e-format
        (let ((unit (ash #x200 (logand (rd8 (+ h #x18E)) 15))))
          (declare (type u64 unit))
          (say 1 "ctr: NCSD, partition 0 at " (hex (* unit (rd32 (+ h #x120))) 1))
          (ncch-load (* unit (rd32 (+ h #x120))) (* unit (rd32 (+ h #x124))))))))

;;; ---- 3DSX -------------------------------------------------------------------------------------------

(defun tdsx-relocate (seg base table abs-count rel-count)
  "the relocations of segment SEG (at BASE) from TABLE: ABS-COUNT absolute ones, then REL-COUNT relative
   ones -> the address after them"
  (declare (type u32 seg base table abs-count rel-count) (ignorable seg))
  (let ((t2 table))
    (declare (type u32 t2))
    (dotimes (pass 2)
      (let ((pos base) (n (if (= pass 0) abs-count rel-count)))
        (declare (type u32 pos n))
        (dotimes (k n)
          (let ((skip (rd16 t2)) (patches (rd16 (+ t2 2))))
            (setq pos (+ pos (* 4 skip)) t2 (+ t2 4))
            (dotimes (j patches)
              (let ((v (+ +code-base+ (rd32 pos))))
                (wr32 pos (if (= pass 0) v (wrap 32 (- v pos))))
                (setq pos (+ pos 4))))))))
    t2))

(defun tdsx-load ()
  "a 3DSX: its segments placed and relocated -> FMT-OK or an error"
  (let* ((size (host-file-size *img-handle*)) (f (if (or (< size #x40) (> size #x10000000)) 0 (stage-read 0 size))))
    (declare (type s64 size) (type u32 f))
    (if (= f 0)
        fmt-e-format
        (let* ((hsize (rd16 (+ f 4))) (rsize (rd16 (+ f 6))) (code (rd32 (+ f #x10))) (ro (rd32 (+ f #x14)))
               (data (rd32 (+ f #x18))) (bss (rd32 (+ f #x1C)))
               (code-pages (ceiling code +page+)) (ro-pages (ceiling ro +page+)) (data-pages (ceiling data +page+))
               (rel (+ f hsize)) (src (+ rel (* 3 rsize)))
               (ro-at (+ +code-base+ (* code-pages +page+))) (data-at (+ ro-at (* ro-pages +page+))))
          (declare (type u32 hsize rsize code ro data bss code-pages ro-pages data-pages rel src ro-at data-at))
          (if (or (< data bss) (< rsize 8))
              fmt-e-format
              (progn
                (guest-move +code-base+ src code)
                (guest-move ro-at (+ src code) ro)
                (guest-move data-at (+ src code ro) (- data bss))
                (host-mem-zero (+ data-at (- data bss)) (- (* data-pages +page+) (- data bss)))
                (let ((tab (+ src code ro (- data bss))))
                  (declare (type u32 tab))
                  (setq tab (tdsx-relocate 0 +code-base+ tab (rd32 rel) (rd32 (+ rel 4))))
                  (setq tab (tdsx-relocate 1 ro-at tab (rd32 (+ rel rsize)) (rd32 (+ rel rsize 4))))
                  (tdsx-relocate 2 data-at tab (rd32 (+ rel (* 2 rsize))) (rd32 (+ rel (* 2 rsize) 4))))
                (setf (aref *seg-addr* 0) +code-base+ (aref *seg-pages* 0) code-pages (aref *seg-size* 0) code
                      (aref *seg-addr* 1) ro-at (aref *seg-pages* 1) ro-pages (aref *seg-size* 1) ro
                      (aref *seg-addr* 2) data-at (aref *seg-pages* 2) data-pages (aref *seg-size* 2) data)
                (setq *bss-size* 0 *stack-size* #x40000 *main-prio* #x30 *kernel-version* #x22C *system-mode* 0)
                (mem-set-linear *kernel-version*)
                (dotimes (i 3)
                  (let ((n (* (aref *seg-pages* i) +page+)))
                    (fc-alloc (aref *seg-addr* i) n 1)
                    (ctr-map (aref *seg-addr* i) n (if (= i 2) +ms-private+ +ms-code+)
                             (case i (0 (logior +perm-r+ +perm-x+)) (1 +perm-r+) (t (logior +perm-r+ +perm-w+))))))
                (when (> hsize #x20)
                  (let ((smdh (rd32 (+ f #x20))) (smdh-size (rd32 (+ f #x24))) (romfs (rd32 (+ f #x28))))
                    (when (and (> smdh-size 0) (<= (+ smdh smdh-size) size)) (smdh-read (+ f smdh) smdh-size))
                    ;; a 3DSX's RomFS is level 3 itself
                    (when (and (> romfs 0) (< romfs size))
                      (setq *romfs-file* *img-handle* *romfs-lv3* romfs *romfs-size* (- size romfs)))))
                (say 1 "ctr: 3DSX, text " (udec code) " bytes, rodata " (udec ro) ", data " (udec data)
                     " (bss " (udec bss) ")")
                fmt-ok))))))

;;; ---- the image ---------------------------------------------------------------------------------------

(defun ctr-load-image (path len)
  "the program the image at the host path PATH (LEN bytes) holds: its code placed, its parameters kept ->
   FMT-OK or an error (said)"
  (declare (type u32 path len))
  (let ((fh (host-file-open path len)))
    (if (< fh 0)
        fmt-e-io
        (progn
          (mem-set-mode 0)
          (setq *img-handle* fh *romfs-file* #xFFFFFFFF *romfs-lv3* 0 *romfs-size* 0 *title-len* 0 *title-id* 0)
          (let ((h (stage-read 0 #x200)))
            (cond ((= h 0) fmt-e-format)
                  ((bytes= h "3DSX") (setq *image-kind* +kind-3dsx+) (tdsx-load))
                  ((bytes= (+ h #x100) "NCSD") (setq *image-kind* +kind-ncsd+) (ncsd-load))
                  ((bytes= (+ h #x100) "NCCH") (setq *image-kind* +kind-ncch+) (ncch-load 0 0))
                  ((= (rd32 h) #x2020) (setq *image-kind* +kind-cia+) (cia-load))
                  (t (say 0 "ctr: the image is no CIA, NCSD, NCCH or 3DSX") fmt-e-format)))))))

