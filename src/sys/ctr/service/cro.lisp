;;;; cro.lisp - the CRO and CRS modules: their checks, their rebase to an address, their links, their unload.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A port of ScarletNX's src/3ds/services/cro.c [SCARLETNX], itself Azahar's
;;;; service/ldr_ro/cro_helper.cpp [AZAHAR] (unverified on a console). ldr:ro
;;;; (ldr.lisp) calls it. A module's header starts 80h into it (after its
;;;; hash): 46 little-endian words, CRO-F names them; the tables they point
;;;; at hold records of 1 to 20 bytes (CRO-RECORD). A segment tag is the
;;;; segment's index in its low 4 bits, the offset in it above them.
;;;;
;;;; Every write a load, a link or an unload makes goes through a journal
;;;; (CRO-BEGIN, CRO-FINISH): when one step fails the words it changed get
;;;; their bytes back, so a refused module leaves the memory as it was. The
;;;; journal holds 256K writes of up to 4 bytes (4 MiB of the staging area);
;;;; a load that needs more fails, said.

(in-package :sys.ctr.hle)

(defconstant +cro-magic+ #x304F5243)          ; "CRO0"
(defconstant +cro-fixd+ #x44584946)           ; "FIXD"
(defconstant +cro-header+ #x138)              ; the header, its hash included
(defconstant +cro-max-size+ #x10000000)
(defconstant +cro-undo-most+ #x40000)

;; the header's fields, by their index from 80h
(defconstant +f-magic+ 0) (defconstant +f-name+ 1) (defconstant +f-next+ 2) (defconstant +f-previous+ 3)
(defconstant +f-file-size+ 4) (defconstant +f-bss-size+ 5) (defconstant +f-fixed-size+ 6)
(defconstant +f-on-unresolved+ 11) (defconstant +f-code-offset+ 12) (defconstant +f-code-size+ 13)
(defconstant +f-data-offset+ 14) (defconstant +f-data-size+ 15) (defconstant +f-module-name+ 16)
(defconstant +f-module-name-size+ 17) (defconstant +f-segments+ 18) (defconstant +f-segment-num+ 19)
(defconstant +f-export-named+ 20) (defconstant +f-export-named-num+ 21) (defconstant +f-export-indexed+ 22)
(defconstant +f-export-indexed-num+ 23) (defconstant +f-export-strings+ 24) (defconstant +f-export-strings-size+ 25)
(defconstant +f-export-tree+ 26) (defconstant +f-export-tree-num+ 27) (defconstant +f-import-modules+ 28)
(defconstant +f-import-module-num+ 29) (defconstant +f-external+ 30) (defconstant +f-external-num+ 31)
(defconstant +f-import-named+ 32) (defconstant +f-import-named-num+ 33) (defconstant +f-import-indexed+ 34)
(defconstant +f-import-indexed-num+ 35) (defconstant +f-import-anonymous+ 36) (defconstant +f-import-anonymous-num+ 37)
(defconstant +f-import-strings+ 38) (defconstant +f-import-strings-size+ 39) (defconstant +f-static-anonymous+ 40)
(defconstant +f-static-anonymous-num+ 41) (defconstant +f-internal+ 42) (defconstant +f-internal-num+ 43)
(defconstant +f-static+ 44) (defconstant +f-static-num+ 45) (defconstant +f-fix0+ 46)

(defconstant +reloc-nothing+ 0) (defconstant +reloc-absolute+ 2) (defconstant +reloc-relative+ 3)
(defconstant +reloc-absolute2+ 38)
(defconstant +seg-code+ 0) (defconstant +seg-data+ 2) (defconstant +seg-bss+ 3)

(declaim (type u32 *cro-module* *cro-size* *cro-buffer* *cro-failed* *cro-undo* *cro-undo-n* *cro-data-image*
               *cro-data-target* *cro-data-size* *cro-name-at* *cro-busy*))
(defparameter *cro-busy* 0)           ; a transaction runs
(defparameter *cro-module* 0)         ; its module, its size, the buffer it was mapped from
(defparameter *cro-size* 0)
(defparameter *cro-buffer* 0)
(defparameter *cro-failed* 0)
(defparameter *cro-undo* 0)           ; the journal: each write's address, size and old bytes (16 bytes a write)
(defparameter *cro-undo-n* 0)
(defparameter *cro-data-image* 0)     ; LoadCRO_New: imports land in .data's image, which moves to its target
(defparameter *cro-data-target* 0)
(defparameter *cro-data-size* 0)
(defparameter *cro-name-at* 0)        ; a name's address, CRO-NAME's other answer

;; the modules ldr:ro (ldr.lisp) loaded, which a relocation may not write the metadata of: the static module (its
;; address, size, the buffer it was mapped from), then up to 32 CROs
(declaim (type u32 *ldr-crs* *ldr-crs-size* *ldr-buffer* *ldr-count*)
         (type (simple-array u32 (32)) *ldr-address* *ldr-buf* *ldr-size* *ldr-data* *ldr-data-size* *ldr-bss*
               *ldr-bss-size*))
(defparameter *ldr-crs* 0)
(defparameter *ldr-crs-size* 0)
(defparameter *ldr-buffer* 0)
(defparameter *ldr-count* 0)
(defparameter *ldr-address* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *ldr-buf* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *ldr-size* (make-array 32 :element-type 'u32 :initial-element 0))   ; the fixed size it keeps
(defparameter *ldr-data* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *ldr-data-size* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *ldr-bss* (make-array 32 :element-type 'u32 :initial-element 0))
(defparameter *ldr-bss-size* (make-array 32 :element-type 'u32 :initial-element 0))

(defun cro-reset ()
  (when (= *cro-undo* 0) (setq *cro-undo* (stage-alloc (* 16 +cro-undo-most+))))
  (setq *cro-busy* 0 *cro-undo-n* 0 *ldr-crs* 0 *ldr-crs-size* 0 *ldr-buffer* 0 *ldr-count* 0)
  nil)

;;; ---- the journal ---------------------------------------------------------------------------------

(defun cro-begin (module size buffer)
  (declare (type u32 module size buffer))
  (setq *cro-busy* 1 *cro-module* module *cro-size* size *cro-buffer* buffer *cro-failed* 0 *cro-undo-n* 0
        *cro-data-size* 0)
  t)

(defun cro-good-p () (and (= *cro-busy* 1) (= *cro-failed* 0)))

(defun cro-write (at value bytes)
  "BYTES (1 or 4) of VALUE at AT, the old ones kept in the journal; nothing once the transaction failed"
  (declare (type u32 at value bytes))
  (cond ((= *cro-failed* 1) nil)
        ((>= *cro-undo-n* +cro-undo-most+)
         (say 0 "ctr: ldr:ro: a load needs more than " (udec +cro-undo-most+) " writes: it fails")
         (setq *cro-failed* 1) nil)
        (t (let ((e (+ *cro-undo* (* 16 *cro-undo-n*))))
             (declare (type u32 e))
             (wr32 e at) (wr32 (+ e 4) bytes) (wr32 (+ e 8) (if (= bytes 4) (rd32 at) (rd8 at)))
             (setq *cro-undo-n* (+ *cro-undo-n* 1))
             (if (= bytes 4) (wr32 at value) (wr8 at value))
             t))))

(defun cro-w32 (at v) (declare (type u32 at v)) (cro-write at v 4))
(defun cro-w8 (at v) (declare (type u32 at v)) (cro-write at v 1))

(defun cro-finish (commit)
  "the transaction ends: kept when COMMIT and nothing failed, else every write undone -> T when kept"
  (let ((ok (and commit (= *cro-failed* 0))))
    (unless ok
      (loop while (> *cro-undo-n* 0)
            do (setq *cro-undo-n* (- *cro-undo-n* 1))
               (let* ((e (+ *cro-undo* (* 16 *cro-undo-n*))) (at (rd32 e)) (old (rd32 (+ e 8))))
                 (declare (type u32 e at old))
                 (if (= (rd32 (+ e 4)) 4) (wr32 at old) (wr8 at old)))))
    (setq *cro-busy* 0 *cro-undo-n* 0)
    ok))

(defun cro-copy (to from size)
  "SIZE bytes from FROM to TO through the journal"
  (declare (type u32 to from size))
  (let ((k 0))
    (declare (type u32 k))
    (loop while (and (< (+ k 3) size) (= *cro-failed* 0)) do (cro-w32 (+ to k) (rd32 (+ from k))) (setq k (+ k 4)))
    (loop while (and (< k size) (= *cro-failed* 0)) do (cro-w8 (+ to k) (rd8 (+ from k))) (setq k (+ k 1))))
  (= *cro-failed* 0))

(defun cro-zero (to size)
  (declare (type u32 to size))
  (let ((k 0))
    (declare (type u32 k))
    (loop while (and (< (+ k 3) size) (= *cro-failed* 0)) do (cro-w32 (+ to k) 0) (setq k (+ k 4)))
    (loop while (and (< k size) (= *cro-failed* 0)) do (cro-w8 (+ to k) 0) (setq k (+ k 1))))
  (= *cro-failed* 0))

;;; ---- the header and its tables -------------------------------------------------------------------

(defun cro-faddr (m i) (declare (type u32 m i)) (+ m #x80 (* 4 i)))
(defun cro-f (m i) (declare (type u32 m i)) (rd32 (cro-faddr m i)))
(defun cro-set-f (m i v) (declare (type u32 m i v)) (cro-w32 (cro-faddr m i) v))

(defun cro-record (table)
  "the record size of the table whose offset is header field TABLE (from the code's on)"
  (declare (type u32 table))
  (case (floor (- table +f-code-offset+) 2)
    (3 12) (4 8) (5 4) (7 8) (8 20) (9 12) (10 8) (11 8) (12 8) (14 8) (15 12) (16 12) (t 1)))

(defun cro-entry (m table i) (declare (type u32 m table i)) (+ (cro-f m table) (* i (cro-record table))))

(defun cro-tag (m tag)
  "the address a segment tag names in module M (rebased), 0 for none"
  (declare (type u32 m tag))
  (let ((index (logand tag 15)) (offset (ash tag -4)))
    (declare (type u32 index offset))
    (if (>= index (cro-f m +f-segment-num+))
        0
        (let* ((s (cro-entry m +f-segments+ index)) (base (rd32 s)) (size (rd32 (+ s 4))))
          (declare (type u32 s base size))
          (if (or (>= offset size) (> base (- #xFFFFFFFF offset))) 0 (+ base offset))))))

(defun cro-name (at most)
  "the NUL-terminated name at AT within MOST bytes -> its size with the terminator, 0 when none ends there"
  (declare (type u32 at most))
  (let ((n 0) (r 0))
    (declare (type u32 n r))
    (loop while (and (= r 0) (< n most)) do (when (= (rd8 (+ at n)) 0) (setq r (+ n 1))) (setq n (+ n 1)))
    (setq *cro-name-at* at)
    r))

(defun cro-same-name-p (a as b bs)
  (declare (type u32 a as b bs))
  (and (/= as 0) (= as bs) (let ((same t)) (dotimes (i as) (unless (= (rd8 (+ a i)) (rd8 (+ b i))) (setq same nil))) same)))

(defun cro-table-name (m name strings)
  "the name at NAME, which header field STRINGS's table must hold -> its size (0: none), its address in
   *CRO-NAME-AT*"
  (declare (type u32 m name strings))
  (let ((first (cro-f m strings)) (size (cro-f m (+ strings 1))))
    (declare (type u32 first size))
    (if (or (< name first) (>= (- name first) size)) 0 (cro-name name (- size (- name first))))))

(defun cro-module-name (m) (declare (type u32 m)) (cro-name (cro-f m +f-module-name+) (cro-f m +f-module-name-size+)))

(defun cro-strings-end-p (at size) (declare (type u32 at size)) (or (= size 0) (= (rd8 (+ at size -1)) 0)))

;;; ---- the checks of a module as it was handed over (file offsets) ---------------------------------

(defun cro-file-range-p (size at count width)
  (declare (type u32 size at count width))
  (and (<= at size) (<= count (floor (- size at) width)) (or (= count 0) (>= at +cro-header+))))

(defun cro-file-name-p (m name strings)
  (declare (type u32 m name strings))
  (let ((first (cro-f m strings)) (size (cro-f m (+ strings 1))))
    (declare (type u32 first size))
    (and (>= name first) (< (- name first) size) (/= (cro-name (+ m name) (- size (- name first))) 0))))

(defun cro-file-tag-p (m tag width)
  (declare (type u32 m tag width))
  (let ((index (logand tag 15)) (offset (ash tag -4)))
    (declare (type u32 index offset))
    (and (< index (cro-f m +f-segment-num+))
         (let ((bytes (rd32 (+ m (cro-entry m +f-segments+ index) 4))))
           (declare (type u32 bytes))
           (and (<= offset bytes) (<= width (- bytes offset)))))))

(defun cro-file-batch-p (m batch table)
  "T when BATCH (a file offset) starts a batch of TABLE's relocations that ends in it"
  (declare (type u32 m batch table))
  (let ((first (cro-f m table)) (count (cro-f m (+ table 1))) (ends nil))
    (declare (type u32 first count))
    (when (and (>= batch first) (= (mod (- batch first) 12) 0) (< (floor (- batch first) 12) count))
      (let ((i (floor (- batch first) 12)))
        (declare (type u32 i))
        (loop while (< i count) do (when (/= (rd8 (+ m first (* 12 i) 5)) 0) (setq ends t)) (setq i (+ i 1)))))
    ends))

(defun cro-validate (m size crs)
  "T when module M (SIZE bytes, CRS 1 for the static module) holds together: its tables in the file, its
   segments, its names, its records' tags and batches"
  (declare (type u32 m size crs))
  (block v
    (when (or (< size +cro-header+) (> size +cro-max-size+) (> size (- #xFFFFFFFF m))
              (not (ctr-range-mapped-p m size)) (/= (cro-f m +f-magic+) +cro-magic+) (> (cro-f m +f-file-size+) size))
      (return-from v nil))
    (let ((file (cro-f m +f-file-size+)) (segments (cro-f m +f-segment-num+)))
      (declare (type u32 file segments))
      (when (< file +cro-header+) (return-from v nil))
      (dotimes (k 17)
        (let ((f (+ +f-code-offset+ (* 2 k))))
          (declare (type u32 f))
          (unless (cro-file-range-p file (cro-f m f) (cro-f m (+ f 1)) (cro-record f)) (return-from v nil))))
      (when (or (= segments 0) (> segments 16)) (return-from v nil))
      (dotimes (i segments)
        (let* ((at (+ m (cro-entry m +f-segments+ i))) (off (rd32 at)) (bytes (rd32 (+ at 4))) (type (rd32 (+ at 8))))
          (declare (type u32 at off bytes type))
          (when (or (> type +seg-bss+) (> bytes (- #xFFFFFFFF off))) (return-from v nil))
          (when (and (= crs 0) (/= type +seg-bss+) (not (cro-file-range-p file off bytes 1))) (return-from v nil))
          (dotimes (j i)
            (let* ((o (+ m (cro-entry m +f-segments+ j))) (o-off (rd32 o)) (o-size (rd32 (+ o 4))) (o-type (rd32 (+ o 8))))
              (declare (type u32 o o-off o-size o-type))
              (when (and (= crs 0) (/= type +seg-bss+) (/= o-type +seg-bss+) (> bytes 0) (> o-size 0)
                         (< off (+ o-off o-size)) (< o-off (+ off bytes)))
                (return-from v nil))))
          (when (and (= crs 0) (= type +seg-data+) (> bytes 0)
                     (or (/= off (cro-f m +f-data-offset+)) (> bytes (cro-f m +f-data-size+))))
            (return-from v nil))
          (when (and (= crs 0) (= type +seg-code+) (> bytes 0)
                     (or (/= off (cro-f m +f-code-offset+)) (> bytes (cro-f m +f-code-size+))))
            (return-from v nil))))
      (when (= (cro-name (+ m (cro-f m +f-module-name+)) (cro-f m +f-module-name-size+)) 0) (return-from v nil))
      (dotimes (i (cro-f m +f-export-named-num+))
        (let ((at (+ m (cro-entry m +f-export-named+ i))))
          (declare (type u32 at))
          (unless (and (cro-file-name-p m (rd32 at) +f-export-strings+) (cro-file-tag-p m (rd32 (+ at 4)) 1))
            (return-from v nil))))
      (dotimes (k 3)
        (let* ((table (case k (0 +f-external+) (1 +f-internal+) (t +f-static+)))
               (first (cro-f m table)) (count (cro-f m (+ table 1))))
          (declare (type u32 table first count))
          (dotimes (i count)
            (let* ((at (+ m first (* 12 i))) (type (rd8 (+ at 4))))
              (declare (type u32 at type))
              (unless (or (= type +reloc-nothing+) (= type +reloc-absolute+) (= type +reloc-relative+)
                          (= type +reloc-absolute2+))
                (return-from v nil))
              (when (and (/= table +f-static+) (not (cro-file-tag-p m (rd32 at) (if (= type 0) 1 4)))) (return-from v nil))
              (when (and (= table +f-internal+) (>= (rd8 (+ at 5)) segments)) (return-from v nil))))
          (when (and (> count 0) (/= table +f-internal+) (= (rd8 (+ m first (* 12 (- count 1)) 5)) 0))
            (return-from v nil))))
      (dotimes (k 3)
        (let ((table (case k (0 +f-import-named+) (1 +f-import-indexed+) (t +f-import-anonymous+))))
          (declare (type u32 table))
          (dotimes (i (cro-f m (+ table 1)))
            (let ((at (+ m (cro-entry m table i))))
              (declare (type u32 at))
              (when (and (= table +f-import-named+) (not (cro-file-name-p m (rd32 at) +f-import-strings+)))
                (return-from v nil))
              (unless (cro-file-batch-p m (rd32 (+ at 4)) +f-external+) (return-from v nil))))))
      (dotimes (i (cro-f m +f-import-module-num+))
        (let ((at (+ m (cro-entry m +f-import-modules+ i))))
          (declare (type u32 at))
          (unless (cro-file-name-p m (rd32 at) +f-import-strings+) (return-from v nil))
          (dotimes (j 2)
            (let* ((table (if (= j 1) +f-import-anonymous+ +f-import-indexed+)) (pair (+ at 4 (* 8 j)))
                   (off (rd32 pair)) (count (rd32 (+ pair 4))) (first (cro-f m table))
                   (bytes (* 8 (cro-f m (+ table 1)))))
              (declare (type u32 table pair off count first bytes))
              (when (and (> count 0) (or (< off first) (> (- off first) bytes) (/= (mod (- off first) 8) 0)
                                         (> count (floor (- bytes (- off first)) 8))))
                (return-from v nil))))))
      (dotimes (i (cro-f m +f-static-anonymous-num+))
        (let ((at (+ m (cro-entry m +f-static-anonymous+ i))))
          (declare (type u32 at))
          (unless (and (cro-file-tag-p m (rd32 at) 1) (cro-file-batch-p m (rd32 (+ at 4)) +f-static+))
            (return-from v nil)))))
    t))

;;; ---- relocations ---------------------------------------------------------------------------------

(declaim (type u32 *cro-old-data* *cro-out1* *cro-out2*))
(defparameter *cro-old-data* 0)       ; CRO-REBASE-SEGMENTS: where .data's image was
(defparameter *cro-out1* 0)           ; CRO-DATA and CRO-CODE's answers
(defparameter *cro-out2* 0)

(defun cro-metadata-p (m buffer size target)
  "T when the word at TARGET is module M's header or one of its tables (at M or at its BUFFER), which no
   relocation may change"
  (declare (type u32 m buffer size target))
  (let ((off #xFFFFFFFF) (r nil))
    (declare (type u32 off))
    (cond ((and (< target (+ m size)) (> (+ target 4) m)) (if (< target m) (setq r t) (setq off (- target m))))
          ((and (< target (+ buffer size)) (> (+ target 4) buffer)) (if (< target buffer) (setq r t) (setq off (- target buffer)))))
    (when (and (not r) (/= off #xFFFFFFFF))
      (if (< off +cro-header+)
          (setq r t)
          (dotimes (k 15)
            (let* ((f (+ +f-module-name+ (* 2 k))) (first (- (cro-f m f) m)) (bytes (* (cro-f m (+ f 1)) (cro-record f))))
              (when (and (> bytes 0) (< off (+ first bytes)) (< first (+ off 4))) (setq r t))))))
    r))

(defun cro-relocation-target-p (target)
  (declare (type u32 target))
  (and (= *cro-busy* 1) (not (cro-metadata-p *cro-module* *cro-buffer* *cro-size* target))
       (or (= *ldr-crs* 0) (not (cro-metadata-p *ldr-crs* *ldr-buffer* *ldr-crs-size* target)))
       (let ((ok t))
         (dotimes (i *ldr-count*)
           (when (cro-metadata-p (aref *ldr-address* i) (aref *ldr-buf* i) (aref *ldr-size* i) target) (setq ok nil)))
         ok)))

(defun cro-relocate (target type addend symbol future)
  "one relocation of TYPE at TARGET: SYMBOL + ADDEND, less FUTURE (the word's own address once loaded) for a
   relative one -> T, NIL for a kind not applied or a target that is metadata"
  (declare (type u32 target type addend symbol future))
  (cond ((= type +reloc-nothing+) t)
        ((not (cro-relocation-target-p target)) nil)
        ((or (= type +reloc-absolute+) (= type +reloc-absolute2+)) (cro-w32 target (wrap 32 (+ symbol addend))))
        ((= type +reloc-relative+) (cro-w32 target (wrap 32 (- (+ symbol addend) future))))
        (t nil)))

(defun cro-relocation-address (m record)
  "the address relocation RECORD of module M names, 0 for none (its tag past its segment)"
  (declare (type u32 m record))
  (let* ((tag (rd32 record)) (target (cro-tag m tag)))
    (declare (type u32 tag target))
    (if (= target 0)
        0
        (let ((size (rd32 (+ (cro-entry m +f-segments+ (logand tag 15)) 4))) (width (if (= (rd8 (+ record 4)) 0) 1 4))
              (off (ash tag -4)))
          (declare (type u32 size width off))
          (if (and (<= off size) (<= width (- size off))) target 0)))))

(defun cro-batch (m batch end symbol reset)
  "the batch of module M's relocations from BATCH (up to END) to SYMBOL; its state byte 1, or 0 with RESET"
  (declare (type u32 m batch end symbol reset))
  (block b
    (when (and (= symbol 0) (= reset 0)) (return-from b nil))
    (let ((at batch) (ended nil))
      (declare (type u32 at))
      (loop while (and (< at end) (not ended))
            do (let ((target (cro-relocation-address m at)))
                 (declare (type u32 target))
                 (when (= target 0) (return-from b nil))
                 (let ((future (if (and (> *cro-data-size* 0) (>= target *cro-data-image*)
                                        (< (- target *cro-data-image*) *cro-data-size*))
                                   (+ *cro-data-target* (- target *cro-data-image*)) target)))
                   (declare (type u32 future))
                   (unless (cro-relocate target (rd8 (+ at 4)) (rd32 (+ at 8)) symbol future) (return-from b nil)))
                 (if (/= (rd8 (+ at 5)) 0) (setq ended t) (setq at (+ at 12)))))
      (unless ended (return-from b nil))
      (cro-w8 (+ batch 6) (if (= reset 1) 0 1))
      (= *cro-failed* 0))))

(defun cro-import-batch (m batch symbol reset)
  (declare (type u32 m batch symbol reset))
  (let ((first (cro-f m +f-external+)) (count (cro-f m +f-external-num+)))
    (declare (type u32 first count))
    (and (>= batch first) (= (mod (- batch first) 12) 0) (< (floor (- batch first) 12) count)
         (cro-batch m batch (+ first (* 12 count)) symbol reset))))

(defun cro-find-export (m nat nsz)
  "the address module M exports under the name of NSZ bytes at NAT, 0 for none"
  (declare (type u32 m nat nsz))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i (cro-f m +f-export-named-num+))
      (when (= r 0)
        (let* ((at (cro-entry m +f-export-named+ i)) (sz (cro-table-name m (rd32 at) +f-export-strings+)) (a *cro-name-at*))
          (declare (type u32 at sz a))
          (when (cro-same-name-p a sz nat nsz) (setq r (cro-tag m (rd32 (+ at 4))))))))
    r))

(defun cro-find-atexit (m)
  "the address module M exports as nnroAeabiAtexit_, 0 for none"
  (declare (type u32 m))
  (let ((r 0))
    (declare (type u32 r))
    (dotimes (i (cro-f m +f-export-named-num+))
      (when (= r 0)
        (let* ((at (cro-entry m +f-export-named+ i)) (sz (cro-table-name m (rd32 at) +f-export-strings+)) (a *cro-name-at*))
          (declare (type u32 at sz a))
          (when (and (= sz 17) (bytes= a "nnroAeabiAtexit_")) (setq r (cro-tag m (rd32 (+ at 4))))))))
    r))

(defun cro-next (m) (declare (type u32 m)) (cro-f m +f-next+))

;;; ---- rebase --------------------------------------------------------------------------------------

(defun cro-rebase-word (m at first end)
  "the file offset at AT becomes an address (+ M), which must lie in [FIRST, END); 0 stays 0"
  (declare (type u32 m at) (type u64 first end))
  (let ((v (rd32 at)))
    (declare (type u32 v))
    (or (= v 0)
        (let ((a (+ v m)))
          (and (>= a first) (< a end) (<= a #xFFFFFFFF) (cro-w32 at a))))))

(defun cro-rebase-header (m size)
  (declare (type u32 m size))
  (block h
    (when (or (/= (cro-f m +f-magic+) +cro-magic+) (/= (cro-f m +f-next+) 0) (/= (cro-f m +f-previous+) 0)
              (> (cro-f m +f-file-size+) +cro-max-size+) (> (cro-f m +f-bss-size+) +cro-max-size+)
              (/= (cro-f m +f-fixed-size+) 0) (< (cro-f m +f-code-offset+) +cro-header+))
      (return-from h nil))
    ;; a CRO file lays its tables out in this order
    (let ((previous (cro-f m +f-code-offset+)))
      (declare (type u32 previous))
      (dotimes (k 17)
        (let ((cur (cro-f m (case k (0 +f-module-name+) (1 +f-segments+) (2 +f-export-named+) (3 +f-export-tree+)
                              (4 +f-export-indexed+) (5 +f-export-strings+) (6 +f-import-modules+) (7 +f-external+)
                              (8 +f-import-named+) (9 +f-import-indexed+) (10 +f-import-anonymous+)
                              (11 +f-import-strings+) (12 +f-static-anonymous+) (13 +f-internal+) (14 +f-static+)
                              (15 +f-data-offset+) (t +f-file-size+)))))
          (declare (type u32 cur))
          (when (< cur previous) (return-from h nil))
          (setq previous cur))))
    (unless (cro-rebase-word m (cro-faddr m +f-name+) 0 #x100000000) (return-from h nil))
    (dotimes (k 17)
      (let ((f (+ +f-code-offset+ (* 2 k))))
        (declare (type u32 f))
        (unless (cro-rebase-word m (cro-faddr m f) 0 #x100000000) (return-from h nil))
        (when (> (+ (cro-f m f) (* (cro-f m (+ f 1)) (cro-record f))) (+ m size)) (return-from h nil))))
    t))

(defun cro-rebase-segments (m size data data-size bss bss-size)
  "each segment's offset an address: .data's DATA, .bss's BSS, the others' in the module; where .data's
   image was in *CRO-OLD-DATA*"
  (declare (type u32 m size data data-size bss bss-size))
  (block s
    (let ((previous 0))
      (declare (type u32 previous))
      (dotimes (i (cro-f m +f-segment-num+))
        (let* ((at (cro-entry m +f-segments+ i)) (off (rd32 at)) (bytes (rd32 (+ at 4))) (type (rd32 (+ at 8)))
               (new off))
          (declare (type u32 at off bytes type new))
          (cond ((and (= type +seg-data+) (> bytes 0))
                 (when (> bytes data-size) (return-from s nil))
                 (setq previous off new data))
                ((and (= type +seg-bss+) (> bytes 0))
                 (when (> bytes bss-size) (return-from s nil))
                 (setq new bss))
                ((/= off 0)
                 (setq new (+ off m))
                 (when (> new (+ m size)) (return-from s nil))))
          (unless (= new off) (cro-w32 at new))))
      (setq *cro-old-data* (+ previous m))
      (= *cro-failed* 0))))

(defun cro-rebase-export-names (m)
  (declare (type u32 m))
  (let ((strings (cro-f m +f-export-strings+)) (ok t))
    (declare (type u32 strings))
    (dotimes (i (cro-f m +f-export-named-num+))
      (unless (cro-rebase-word m (cro-entry m +f-export-named+ i) strings (+ strings (cro-f m +f-export-strings-size+)))
        (setq ok nil)))
    ok))

(defun cro-export-tree-p (m)
  (declare (type u32 m))
  (let ((n (cro-f m +f-export-tree-num+)) (ok t))
    (declare (type u32 n))
    (dotimes (i n)
      (let ((at (cro-entry m +f-export-tree+ i)))
        (declare (type u32 at))
        (when (or (>= (logand (rd16 (+ at 2)) #x7FFF) n) (>= (logand (rd16 (+ at 4)) #x7FFF) n)) (setq ok nil))))
    ok))

(defun cro-rebase-import-modules (m)
  (declare (type u32 m))
  (let* ((strings (cro-f m +f-import-strings+)) (send (+ strings (cro-f m +f-import-strings-size+)))
         (ix (cro-f m +f-import-indexed+)) (ix-end (+ ix (* 8 (cro-f m +f-import-indexed-num+))))
         (an (cro-f m +f-import-anonymous+)) (an-end (+ an (* 8 (cro-f m +f-import-anonymous-num+)))) (ok t))
    (declare (type u32 strings send ix ix-end an an-end))
    (dotimes (i (cro-f m +f-import-module-num+))
      (let ((at (cro-entry m +f-import-modules+ i)))
        (declare (type u32 at))
        ;; an import module with no entries of a kind points at its table's end: that end is in the bound
        (unless (and (cro-rebase-word m at strings send) (cro-rebase-word m (+ at 4) ix (+ ix-end 1))
                     (cro-rebase-word m (+ at 12) an (+ an-end 1)))
          (setq ok nil))))
    ok))

(defun cro-rebase-relocations (m)
  (declare (type u32 m))
  (let* ((table (cro-f m +f-external+)) (end (+ table (* 12 (cro-f m +f-external-num+))))
         (strings (cro-f m +f-import-strings+)) (send (+ strings (cro-f m +f-import-strings-size+))) (ok t))
    (declare (type u32 table end strings send))
    (dotimes (k 3)
      (let ((t2 (case k (0 +f-import-named+) (1 +f-import-indexed+) (t +f-import-anonymous+))))
        (declare (type u32 t2))
        (dotimes (i (cro-f m (+ t2 1)))
          (let ((at (cro-entry m t2 i)))
            (declare (type u32 at))
            (unless (= (rd32 (+ at 4)) 0)
              (unless (cro-rebase-word m (+ at 4) table (+ end 1)) (setq ok nil))
              (when (and (= t2 +f-import-named+) (not (cro-rebase-word m at strings send))) (setq ok nil)))))))
    ok))

(defun cro-reset-external (m)
  "every external relocation to the on-unresolved address, each batch's state 0"
  (declare (type u32 m))
  (block r
    (let ((count (cro-f m +f-external-num+)) (begin t))
      (declare (type u32 count))
      (when (= count 0) (return-from r t))
      (let ((unresolved (cro-tag m (cro-f m +f-on-unresolved+))))
        (declare (type u32 unresolved))
        (when (= (rd8 (+ (cro-entry m +f-external+ (- count 1)) 5)) 0) (return-from r nil))
        (dotimes (i count)
          (let* ((at (cro-entry m +f-external+ i)) (target (cro-relocation-address m at)))
            (declare (type u32 at target))
            (when (= target 0) (return-from r nil))
            (unless (cro-relocate target (rd8 (+ at 4)) (rd32 (+ at 8)) unresolved target) (return-from r nil))
            (when begin (cro-w8 (+ at 6) 0))
            (setq begin (/= (rd8 (+ at 5)) 0)))))
      (= *cro-failed* 0))))

(defun cro-internal (m old-data)
  "module M's internal relocations: each to its symbol segment's address; a word in .data is written in its
   image at OLD-DATA (#xFFFFFFFF: a CRS, whose segments are where they are)"
  (declare (type u32 m old-data))
  (block r
    (let ((segments (cro-f m +f-segment-num+)))
      (declare (type u32 segments))
      (dotimes (i (cro-f m +f-internal-num+))
        (let* ((at (cro-entry m +f-internal+ i)) (tag (rd32 at)) (target (cro-tag m tag)))
          (declare (type u32 at tag target))
          (when (= target 0) (return-from r nil))
          (let* ((type (rd32 (+ (cro-entry m +f-segments+ (logand tag 15)) 8)))
                 (write-at (if (and (= type +seg-data+) (/= old-data #xFFFFFFFF)) (+ old-data (ash tag -4)) target))
                 (sym (rd8 (+ at 5))))
            (declare (type u32 type write-at sym))
            (when (>= sym segments) (return-from r nil))
            (unless (cro-relocate write-at (rd8 (+ at 4)) (rd32 (+ at 8)) (rd32 (cro-entry m +f-segments+ sym)) target)
              (return-from r nil))))))
    (= *cro-failed* 0)))

(defun cro-static-anonymous (m crs)
  (declare (type u32 m crs))
  (block r
    (let* ((table (cro-f m +f-static+)) (end (+ table (* 12 (cro-f m +f-static-num+)))))
      (declare (type u32 table end))
      (dotimes (i (cro-f m +f-static-anonymous-num+))
        (let* ((at (cro-entry m +f-static-anonymous+ i)) (batch (+ (rd32 (+ at 4)) m)))
          (declare (type u32 at batch))
          (when (or (< batch table) (>= batch end) (/= (mod (- batch table) 12) 0)) (return-from r nil))
          (unless (cro-batch crs batch end (cro-tag m (rd32 at)) 0) (return-from r nil)))))
    t))

(defun cro-exit-relocations (m crs)
  "the import of __aeabi_atexit to the first module exporting nnroAeabiAtexit_"
  (declare (type u32 m crs))
  (block r
    (dotimes (i (cro-f m +f-import-named-num+))
      (let* ((at (cro-entry m +f-import-named+ i)) (sz (cro-table-name m (rd32 at) +f-import-strings+)) (a *cro-name-at*))
        (declare (type u32 at sz a))
        (when (= sz 0) (return-from r nil))
        (when (and (= sz 15) (bytes= a "__aeabi_atexit"))
          (let ((mm crs) (symbol 0))
            (declare (type u32 mm symbol))
            (loop while (and (/= mm 0) (= symbol 0)) do (setq symbol (cro-find-atexit mm)) (when (= symbol 0) (setq mm (cro-next mm))))
            (return-from r (and (/= symbol 0) (cro-import-batch m (rd32 (+ at 4)) symbol 0)))))))
    t))

;;; ---- links ---------------------------------------------------------------------------------------

(defun cro-import-named (m crs)
  "module M's named imports not resolved yet, each to the first module of the chain from CRS exporting it"
  (declare (type u32 m crs))
  (block r
    (dotimes (i (cro-f m +f-import-named-num+))
      (let* ((at (cro-entry m +f-import-named+ i)) (batch (rd32 (+ at 4))))
        (declare (type u32 at batch))
        (when (= (rd8 (+ batch 6)) 0)
          (let* ((sz (cro-table-name m (rd32 at) +f-import-strings+)) (a *cro-name-at*) (mm crs) (done nil))
            (declare (type u32 sz a mm))
            (when (= sz 0) (return-from r nil))
            (loop while (and (/= mm 0) (not done))
                  do (let ((symbol (cro-find-export mm a sz)))
                       (declare (type u32 symbol))
                       (if (= symbol 0)
                           (setq mm (cro-next mm))
                           (progn (unless (cro-import-batch m batch symbol 0) (return-from r nil)) (setq done t)))))))))
    t))

(defun cro-import-from (importer at exporter)
  "the batches import module entry AT of IMPORTER takes from EXPORTER's indexed and anonymous exports"
  (declare (type u32 importer at exporter))
  (block r
    (let ((ix (rd32 (+ at 4))) (ix-n (rd32 (+ at 8))) (an (rd32 (+ at 12))) (an-n (rd32 (+ at 16))))
      (declare (type u32 ix ix-n an an-n))
      (dotimes (j ix-n)
        (let* ((im (+ ix (* 8 j))) (index (rd32 im)))
          (declare (type u32 im index))
          (when (>= index (cro-f exporter +f-export-indexed-num+)) (return-from r nil))
          (unless (cro-import-batch importer (rd32 (+ im 4))
                                    (cro-tag exporter (rd32 (cro-entry exporter +f-export-indexed+ index))) 0)
            (return-from r nil))))
      (dotimes (j an-n)
        (let ((im (+ an (* 8 j))))
          (declare (type u32 im))
          (unless (cro-import-batch importer (rd32 (+ im 4)) (cro-tag exporter (rd32 im)) 0) (return-from r nil)))))
    t))

(defun cro-module-import (m crs)
  (declare (type u32 m crs))
  (block r
    (dotimes (i (cro-f m +f-import-module-num+))
      (let* ((at (cro-entry m +f-import-modules+ i)) (sz (cro-table-name m (rd32 at) +f-import-strings+)) (a *cro-name-at*)
             (mm crs) (done nil))
        (declare (type u32 at sz a mm))
        (when (= sz 0) (return-from r nil))
        (loop while (and (/= mm 0) (not done))
              do (let* ((nsz (cro-module-name mm)) (na *cro-name-at*))
                   (declare (type u32 nsz na))
                   (if (cro-same-name-p a sz na nsz)
                       (progn (unless (cro-import-from m at mm) (return-from r nil)) (setq done t))
                       (setq mm (cro-next mm)))))))
    t))

(defun cro-export-named (m target reset)
  "TARGET's named imports that module M exports: resolved to them, or back to TARGET's on-unresolved address
   with RESET"
  (declare (type u32 m target reset))
  (block r
    (let ((unresolved (cro-tag target (cro-f target +f-on-unresolved+))))
      (declare (type u32 unresolved))
      (dotimes (i (cro-f target +f-import-named-num+))
        (let* ((at (cro-entry target +f-import-named+ i)) (batch (rd32 (+ at 4))))
          (declare (type u32 at batch))
          (when (if (= reset 1) (/= (rd8 (+ batch 6)) 0) (= (rd8 (+ batch 6)) 0))
            (let* ((sz (cro-table-name target (rd32 at) +f-import-strings+)) (a *cro-name-at*))
              (declare (type u32 sz a))
              (when (= sz 0) (return-from r nil))
              (let ((symbol (cro-find-export m a sz)))
                (declare (type u32 symbol))
                (when (and (/= symbol 0)
                           (not (cro-import-batch target batch (if (= reset 1) unresolved symbol) reset)))
                  (return-from r nil))))))))
    t))

(defun cro-module-export (m target reset)
  "TARGET's imports of module M by its name: resolved from M, or back to TARGET's on-unresolved address
   with RESET"
  (declare (type u32 m target reset))
  (block r
    (let* ((nsz (cro-module-name m)) (na *cro-name-at*))
      (declare (type u32 nsz na))
      (when (= nsz 0) (return-from r nil))
      (dotimes (i (cro-f target +f-import-module-num+))
        (let* ((at (cro-entry target +f-import-modules+ i)) (sz (cro-table-name target (rd32 at) +f-import-strings+))
               (a *cro-name-at*))
          (declare (type u32 at sz a))
          (when (= sz 0) (return-from r nil))
          (when (cro-same-name-p a sz na nsz)
            (if (= reset 0)
                (unless (cro-import-from target at m) (return-from r nil))
                (let ((unresolved (cro-tag target (cro-f target +f-on-unresolved+))))
                  (declare (type u32 unresolved))
                  (dotimes (j 2)
                    (let ((first (rd32 (+ at 4 (* 8 j)))) (num (rd32 (+ at 8 (* 8 j)))))
                      (declare (type u32 first num))
                      (dotimes (k num)
                        (unless (cro-import-batch target (rd32 (+ first (* 8 k) 4)) unresolved 1)
                          (return-from r nil)))))))))))
    t))

(defun cro-exports (m crs)
  (declare (type u32 m crs))
  (let ((mm crs) (ok t))
    (declare (type u32 mm))
    (loop while (and ok (/= mm 0))
          do (unless (and (cro-export-named m mm 0) (cro-module-export m mm 0)) (setq ok nil))
             (setq mm (cro-next mm)))
    ok))

;;; ---- what ldr:ro calls -----------------------------------------------------------------------------

(defun cro-rebase-start (m size)
  (declare (type u32 m size))
  (and (cro-rebase-header m size) (/= (cro-module-name m) 0)
       (cro-strings-end-p (cro-f m +f-export-strings+) (cro-f m +f-export-strings-size+))))

(defun cro-rebase-tables (m)
  (declare (type u32 m))
  (and (cro-rebase-export-names m) (cro-export-tree-p m) (cro-rebase-import-modules m) (cro-reset-external m)
       (cro-rebase-relocations m) (cro-strings-end-p (cro-f m +f-import-strings+) (cro-f m +f-import-strings-size+))))

(defun cro-rebase (m size data data-size bss bss-size crs)
  "a CRO at M rebased: its header, its segments (.data to DATA, .bss to BSS), its tables, its static and
   internal relocations"
  (declare (type u32 m size data data-size bss bss-size crs))
  (and (cro-rebase-start m size) (cro-rebase-segments m size data data-size bss bss-size) (cro-rebase-tables m)
       (cro-static-anonymous m crs) (cro-internal m *cro-old-data*)))

(defun cro-rebase-crs (m size)
  (declare (type u32 m size))
  (and (cro-rebase-start m size) (cro-rebase-tables m) (cro-internal m #xFFFFFFFF)))

(defun cro-link (m crs)
  (declare (type u32 m crs))
  (and (cro-import-named m crs) (cro-module-import m crs) (cro-exports m crs) (cro-exit-relocations m crs)))

(defun cro-link-load (m crs new)
  "a loaded CRO linked; for LoadCRO_New (NEW 1) its imports land in .data's image, which the load then moves
   to .data's place, each relative one counted from that place"
  (declare (type u32 m crs new))
  (let ((entry 0) (target 0))
    (declare (type u32 entry target))
    (when (= new 1)
      (dotimes (i (cro-f m +f-segment-num+))
        (let ((at (cro-entry m +f-segments+ i)))
          (declare (type u32 at))
          (when (and (= entry 0) (= (rd32 (+ at 8)) +seg-data+))
            (setq entry at target (rd32 at) *cro-data-image* (cro-f m +f-data-offset+) *cro-data-target* (rd32 at)
                  *cro-data-size* (rd32 (+ at 4)))
            (cro-w32 at (cro-f m +f-data-offset+))))))
    (let ((ok (and (cro-import-named m crs) (cro-module-import m crs) (cro-exit-relocations m crs))))
      (unless (= entry 0) (cro-w32 entry target))
      (setq *cro-data-size* 0)
      (and ok (cro-exports m crs)))))

(defun cro-unlink (m crs)
  (declare (type u32 m crs))
  (block r
    (let ((unresolved (cro-tag m (cro-f m +f-on-unresolved+))))
      (declare (type u32 unresolved))
      (dotimes (k 3)
        (let ((t2 (case k (0 +f-import-named+) (1 +f-import-indexed+) (t +f-import-anonymous+))))
          (declare (type u32 t2))
          (dotimes (i (cro-f m (+ t2 1)))
            (unless (cro-import-batch m (rd32 (+ (cro-entry m t2 i) 4)) unresolved 1) (return-from r nil))))))
    (let ((mm crs))
      (declare (type u32 mm))
      (loop while (/= mm 0)
            do (unless (and (cro-export-named m mm 1) (cro-module-export m mm 1)) (return-from r nil))
               (setq mm (cro-next mm))))
    t))

(defun cro-register (m crs auto)
  "M into the CRS's chain: the auto-link one (AUTO 1) or the other"
  (declare (type u32 m crs auto))
  (let ((head (if (= auto 1) (cro-f crs +f-next+) (cro-f crs +f-previous+))))
    (declare (type u32 head))
    (if (/= head 0)
        (let ((tail (cro-f head +f-previous+)))
          (declare (type u32 tail))
          (cro-set-f m +f-previous+ tail)
          (cro-set-f tail +f-next+ m)
          (cro-set-f head +f-previous+ m))
        (progn (cro-set-f m +f-previous+ m)
               (cro-set-f crs (if (= auto 1) +f-next+ +f-previous+) m)))
    (cro-set-f m +f-next+ 0))
  nil)

(defun cro-unregister (m crs)
  (declare (type u32 m crs))
  (let ((next-head (cro-f crs +f-next+)) (previous-head (cro-f crs +f-previous+))
        (next (cro-f m +f-next+)) (previous (cro-f m +f-previous+)))
    (declare (type u32 next-head previous-head next previous))
    (cond ((or (= m next-head) (= m previous-head))
           (unless (= next 0) (cro-set-f next +f-previous+ previous))
           (cro-set-f crs (if (= m previous-head) +f-previous+ +f-next+) next))
          ((/= next 0) (cro-set-f previous +f-next+ next) (cro-set-f next +f-previous+ previous))
          (t (cro-set-f previous +f-next+ 0)
             (cond ((and (/= next-head 0) (= (cro-f next-head +f-previous+) m)) (cro-set-f next-head +f-previous+ previous))
                   ((and (/= previous-head 0) (= (cro-f previous-head +f-previous+) m))
                    (cro-set-f previous-head +f-previous+ previous)))))
    (cro-set-f m +f-next+ 0)
    (cro-set-f m +f-previous+ 0))
  nil)

(defun cro-clear-relocations (m)
  "a module fixed at level 0 keeps its tables: the words its load relocated back to 0, its batches unresolved"
  (declare (type u32 m))
  (block r
    (let ((begin t))
      (dotimes (i (cro-f m +f-external-num+))
        (let* ((at (cro-entry m +f-external+ i)) (target (cro-relocation-address m at)))
          (declare (type u32 at target))
          (when (= target 0) (return-from r nil))
          (unless (= (rd8 (+ at 4)) 0) (cro-w32 target 0))
          (when begin (cro-w8 (+ at 6) 0))
          (setq begin (/= (rd8 (+ at 5)) 0)))))
    (dotimes (i (cro-f m +f-internal-num+))
      (let* ((at (cro-entry m +f-internal+ i)) (target (cro-tag m (rd32 at))))
        (declare (type u32 at target))
        (when (= target 0) (return-from r nil))
        (unless (= (rd8 (+ at 4)) 0) (cro-w32 target 0))))
    t))

(defun cro-unrebase-word (at m) (declare (type u32 at m)) (let ((v (rd32 at))) (unless (= v 0) (cro-w32 at (wrap 32 (- v m))))))

(defun cro-unrebase (m crs)
  "a module's words back to file offsets, its chain fields and fixed size 0, for its unload (CRS 1: the
   static module's)"
  (declare (type u32 m crs))
  (block r
    (when (and (= crs 0) (/= (cro-f m +f-magic+) +cro-fixd+) (not (cro-clear-relocations m))) (return-from r nil))
    (dotimes (i (cro-f m +f-export-named-num+)) (cro-unrebase-word (cro-entry m +f-export-named+ i) m))
    (dotimes (i (cro-f m +f-import-module-num+))
      (let ((at (cro-entry m +f-import-modules+ i)))
        (cro-unrebase-word at m) (cro-unrebase-word (+ at 4) m) (cro-unrebase-word (+ at 12) m)))
    (dotimes (i (cro-f m +f-import-named-num+))
      (let ((at (cro-entry m +f-import-named+ i))) (cro-unrebase-word at m) (cro-unrebase-word (+ at 4) m)))
    (dotimes (i (cro-f m +f-import-indexed-num+)) (cro-unrebase-word (+ (cro-entry m +f-import-indexed+ i) 4) m))
    (dotimes (i (cro-f m +f-import-anonymous-num+)) (cro-unrebase-word (+ (cro-entry m +f-import-anonymous+ i) 4) m))
    (when (= crs 0)
      (dotimes (i (cro-f m +f-segment-num+))
        (let* ((at (cro-entry m +f-segments+ i)) (off (rd32 at)) (bytes (rd32 (+ at 4))) (type (rd32 (+ at 8)))
               (file (cond ((= type +seg-bss+) 0)
                           ((and (= type +seg-data+) (> bytes 0)) (wrap 32 (- (cro-f m +f-data-offset+) m)))
                           ((/= off 0) (wrap 32 (- off m)))
                           (t off))))
          (declare (type u32 at off bytes type file))
          (unless (= file off) (cro-w32 at file)))))
    (cro-set-f m +f-next+ 0)
    (cro-set-f m +f-previous+ 0)
    (cro-set-f m +f-fixed-size+ 0)
    (cro-unrebase-word (cro-faddr m +f-name+) m)
    (dotimes (k 17) (cro-unrebase-word (cro-faddr m (+ +f-code-offset+ (* 2 k))) m))
    (= *cro-failed* 0)))

(defun cro-fix (m level)
  "LoadCRO's fix level: the tables past the level's barrier dropped (FIXD), the size the module keeps -> that
   size, 0 when a code or rodata segment lies past it"
  (declare (type u32 m level))
  (block r
    (when (> level 3) (return-from r 0))
    (let ((barrier (case level (0 +f-fix0+) (1 +f-static-anonymous+) (2 +f-import-modules+) (t +f-export-named+)))
          (end (max +cro-header+ (+ (cro-f m +f-code-offset+) (cro-f m +f-code-size+)))))
      (declare (type u32 barrier end))
      (let ((f +f-module-name+))
        (declare (type u32 f))
        (loop while (< f barrier)
              do (setq end (max end (+ (cro-f m f) (* (cro-f m (+ f 1)) (cro-record f))))) (setq f (+ f 2))))
      (let ((kept (* #x1000 (ceiling end #x1000))))
        (dotimes (i (cro-f m +f-segment-num+))
          (let* ((at (cro-entry m +f-segments+ i)) (type (rd32 (+ at 8))) (base (rd32 at)) (size (rd32 (+ at 4))))
            (declare (type u32 at type base size))
            (when (and (> size 0) (or (= type +seg-code+) (= type 1)) (or (< base m) (> (+ base size) kept)))
              (return-from r 0))))
        (when (> level 0)
          (cro-set-f m +f-magic+ +cro-fixd+)
          (let ((f barrier))
            (declare (type u32 f))
            (loop while (< f +f-fix0+) do (cro-set-f m f end) (cro-set-f m (+ f 1) 0) (setq f (+ f 2)))))
        (cro-set-f m +f-fixed-size+ (- kept m))
        (- kept m)))))

(defun cro-code (m)
  "module M's code segment, its pages: from *CRO-OUT1*, *CRO-OUT2* bytes (0 and 0 for none)"
  (declare (type u32 m))
  (setq *cro-out1* 0 *cro-out2* 0)
  (let ((done nil))
    (dotimes (i (cro-f m +f-segment-num+))
      (let* ((at (cro-entry m +f-segments+ i)) (type (rd32 (+ at 8))) (bytes (rd32 (+ at 4))) (off (rd32 at)))
        (declare (type u32 at type bytes off))
        (when (and (not done) (= type +seg-code+) (> bytes 0))
          (setq *cro-out1* (logand off #xFFFFF000)
                *cro-out2* (- (* #x1000 (ceiling (+ off bytes) #x1000)) (logand off #xFFFFF000))
                done t)))))
  nil)
