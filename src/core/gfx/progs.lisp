;;;; progs.lisp - the program cache: translated modules by their guest program, good while their bytes hash
;;;; the same (the hash decides, civ6-81; writes over the range are only a diagnostic).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One cache for every GPU whose programs are translated at run time (the
;;;; Switch's SM53 code, src/sys/nx/gpudraw.lisp): it names no GPU and no
;;;; ISA; the machine translates and gives the host's module handle.
;;;;
;;;;   key       the program's guest address (the abstract state's PROGRAM
;;;;             IDENTITY), its prefix's (PROGRAM PREFIX, 0 for none), the
;;;;             shade-stage, and the hash of what else the translation
;;;;             reads (the machine's key: the vertex formats, the targets'
;;;;             formats)
;;;;   content   the hash of the guest bytes the translation read (the
;;;;             header and the code to its end), and their range
;;;;   valid     an entry is good while its bytes hash as they did — the hash
;;;;             alone decides (civ6-81). The hash is checked at each use
;;;;             because a CPU store is not sent to the buckets yet (as for
;;;;             textures): with it the cache would keep a program the CPU
;;;;             wrote over. TEXCACHE-RANGE-VALID is still asked (it marks
;;;;             the buckets it asks over, the step 9 answer Q7 (a)), but a
;;;;             range-invalid answer is only a diagnostic now: an unrelated
;;;;             write sharing the 4096 page buckets no longer forces a
;;;;             retranslation of unchanged bytes
;;;;   bound     +PROGS-ENTRIES+ entries; when all are used the next in turn
;;;;             is taken (round robin), its handle given back to free
;;;;             (*PROGS-EVICTED*)
;;;;
;;;;   (progs-find address prefix stage key) -> the entry's index, or
;;;;             +PROGS-ENTRIES+ for none
;;;;   (progs-check i hash) -> 1 when entry I is good for bytes of HASH now
;;;;   (progs-store address prefix stage key hash start bytes handle mask extra)
;;;;             -> its index (a failed translation is stored too, handle
;;;;             0: its draws are skipped with no new translation)
;;;;   (progs-handle i), (progs-mask i), (progs-extra i), (progs-bytes i),
;;;;   (progs-start i)
;;;;   (progs-reset), (progs-say)
;;;;
;;;; The diagnostics (civ6-80): PROGS-FIND counts its lookups and misses (unless QUIET, for PROGS-STORE's
;;;; own lookup), PROGS-CHECK counts checks (civ6-81: checked = hits + hash-bad; range-invalid is only a
;;;; diagnostic), PROGS-STORE
;;;; counts stores per stage and keeps a ring of the last 8 stores; PROGS-SAY prints it all. NX calls it at
;;;; --log 2 and up (src/sys/nx/main.lisp); below that nothing is printed, as before. PROGS-SAY keeps its
;;;; old single line (the present tests' golden output); PROGS-SAY-DETAIL adds the diagnostics to it.

(in-package :present)

(defmacro +progs-entries+ () 512)

(defstruct (progs (:conc-name pgc-))
  (address (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (prefix (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (key (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))   ; key | stage
  (hash (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (start (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (bytes (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (serial (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (handle (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (mask (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))
  (extra (make-array 512 :element-type 'u64 :initial-element 0) :type (simple-array u64 (512)))  ; the machine's
  (corner (make-array 512 :element-type 'u32 :initial-element 0) :type (simple-array u32 (512))) ; FS tex_corner_mask
  ;; 20 words an entry: its texture units (the machine's words, and optional bindless descriptor tags)
  (units (make-array 10240 :element-type 'u32 :initial-element #xFFFFFFFF) :type (simple-array u32 (10240)))
  (unit-bindless (make-array 10240 :element-type 'u64 :initial-element 0) :type (simple-array u64 (10240)))
  (count 0 :type u32) (next 0 :type u32)
  (hits 0 :type u32) (made 0 :type u32) (failed 0 :type u32) (written 0 :type u32) (evicted 0 :type u32)
  ;; diagnostics (civ6-80): lookups / find misses / checks and their hash mismatches (a check's failures
  ;; are hash mismatches now; range-invalid is a diagnostic only, civ6-81), stores per stage, and a ring
  ;; of the last 8 stores (stage, address, prefix, key); PROGS-SAY prints them. Like the counters above
  ;; they are plain u32s, racy under host threads, read only at a summary.
  (lookups 0 :type u32) (find-miss 0 :type u32) (checked 0 :type u32) (range-bad 0 :type u32) (hash-bad 0 :type u32)
  (stage-stored (make-array 6 :element-type 'u32 :initial-element 0) :type (simple-array u32 (6)))
  (tr-n 0 :type u32)
  (tr-stage (make-array 8 :element-type 'u8 :initial-element 0) :type (simple-array u8 (8)))
  (tr-addr (make-array 8 :element-type 'u64 :initial-element 0) :type (simple-array u64 (8)))
  (tr-prefix (make-array 8 :element-type 'u64 :initial-element 0) :type (simple-array u64 (8)))
  (tr-key (make-array 8 :element-type 'u64 :initial-element 0) :type (simple-array u64 (8)))
  (last (make-array 6 :element-type 'u32 :initial-element 512) :type (simple-array u32 (6)))
  (gen 1 :type u64))

(declaim (type progs *progs*) (type u64 *progs-evicted*))
(defparameter *progs* (make-progs))
(defparameter *progs-evicted* 0)        ; the handle of the entry PROGS-STORE took over, 0 for none

(defun progs-reset ()
  (let ((c *progs*))
    (dotimes (i (+progs-entries+)) (setf (aref (pgc-handle c) i) 0))
    (dotimes (s 6) (setf (aref (pgc-last c) s) (+progs-entries+)))
    (setf (pgc-count c) 0 (pgc-next c) 0 (pgc-hits c) 0 (pgc-made c) 0 (pgc-failed c) 0 (pgc-written c) 0
          (pgc-evicted c) 0 (pgc-gen c) (+ (pgc-gen c) 1)
          (pgc-lookups c) 0 (pgc-find-miss c) 0 (pgc-checked c) 0 (pgc-range-bad c) 0 (pgc-hash-bad c) 0
          (pgc-tr-n c) 0)
    (dotimes (s 6) (setf (aref (pgc-stage-stored c) s) 0))
    (dotimes (j 8)
      (setf (aref (pgc-tr-stage c) j) 0 (aref (pgc-tr-addr c) j) 0
            (aref (pgc-tr-prefix c) j) 0 (aref (pgc-tr-key c) j) 0)))
  nil)

(defun progs-find (address prefix stage key &optional quiet)
  "the entry of this key -> its index, or +PROGS-ENTRIES+ when there is none; QUIET: do not count it (this is
   PROGS-STORE's own lookup, not a draw's)"
  (declare (type u64 address prefix key) (type u8 stage))
  (let* ((c *progs*) (k (logxor key stage)) (s (if (< stage 6) stage 0))
         (hint (aref (pgc-last c) s)))
    (declare (type u64 k) (type u32 s hint))
    (unless quiet (setf (pgc-lookups c) (+ (pgc-lookups c) 1)))
    (when (and (< hint (pgc-count c)) (= (aref (pgc-address c) hint) address)
               (= (aref (pgc-prefix c) hint) prefix) (= (aref (pgc-key c) hint) k))
      (return-from progs-find hint))
    (dotimes (i (pgc-count c))
      (when (and (= (aref (pgc-address c) i) address) (= (aref (pgc-prefix c) i) prefix) (= (aref (pgc-key c) i) k))
        (setf (aref (pgc-last c) s) i)
        (return-from progs-find i)))
    (unless quiet (setf (pgc-find-miss c) (+ (pgc-find-miss c) 1)))
    (+progs-entries+)))

(defun progs-check (i hash)
  "1 when entry I is good now: its bytes hash as they did (HASH); the hash alone decides validity (civ6-81)"
  (declare (type u32 i) (type u64 hash))
  (let ((c *progs*))
    (setf (pgc-checked c) (+ (pgc-checked c) 1))
    ;; TEXCACHE-RANGE-VALID is asked first always (it marks the buckets it asks over) and a range-invalid
    ;; answer is counted as a diagnostic, but VALIDITY is the hash alone now (civ6-81): an unrelated write
    ;; sharing the 4096 page buckets no longer forces a retranslation of unchanged bytes. Invariant:
    ;; checked = hits + hash-bad; range-bad overlaps it (a check can be range-invalid AND hash-equal).
    (if (= (texcache-range-valid (aref (pgc-start c) i) (aref (pgc-bytes c) i) (aref (pgc-serial c) i)) 1)
        nil
        (setf (pgc-range-bad c) (+ (pgc-range-bad c) 1)))
    (if (= (aref (pgc-hash c) i) hash)
        (progn (setf (pgc-hits c) (+ (pgc-hits c) 1)) 1)
        (progn (setf (pgc-written c) (+ (pgc-written c) 1) (pgc-hash-bad c) (+ (pgc-hash-bad c) 1)) 0))))

(defmacro progs-resolve (b a stage key hash-fn translate-expr mask-arr entry-arr why-expr unshaded-fn)
  "Look up or translate program B (prefix A) of STAGE with KEY in *PROGS*, updating MASK-ARR/ENTRY-ARR and UNSHADED-FN."
  (let ((slot (gensym "SLOT")) (i (gensym "I")) (hit (gensym "HIT")) (j (gensym "J")) (h (gensym "H")))
    `(if (= ,b 0)
         (progn (,unshaded-fn 0) 0)
         (let* ((,slot (if (= ,stage (gfx-code shade-stage vertex)) 0 1))
                (,i (progs-find ,b ,a ,stage ,key))
                (,hit (not (or (= ,i (+progs-entries+))
                               (= (progs-check ,i (,hash-fn ,b (ldb (byte 32 0) (progs-extra ,i))
                                                            ,a (ldb (byte 32 32) (progs-extra ,i))))
                                  0))))
                (,j (if ,hit ,i ,translate-expr))
                (,h (progs-handle ,j)))
           (declare (type u32 ,slot ,i ,j) (type u64 ,h))
           (setf (aref ,mask-arr ,slot) (progs-mask ,j)
                 (aref ,entry-arr ,slot) ,j)
           (when (= ,h 0)
             (,unshaded-fn (if ,hit 2 (case ,why-expr (255 1) (254 3) (otherwise 2)))))
           ,h))))

(defun progs-store (address prefix stage key hash start bytes handle mask extra)
  "a translation of this key: its bytes' HASH over BYTES from START, its module HANDLE (0: it failed), the banks it
   reads (MASK), a word of the machine's (EXTRA: what it hashed) -> its index; *PROGS-EVICTED* the handle of the
   entry it took over"
  (declare (type u64 address prefix key hash start bytes handle mask extra) (type u8 stage))
   (let* ((c *progs*) (found (progs-find address prefix stage key t))
         (i (cond ((< found (+progs-entries+)) found)
                  ((< (pgc-count c) (+progs-entries+)) (prog1 (pgc-count c) (setf (pgc-count c) (+ (pgc-count c) 1))))
                  (t (prog1 (pgc-next c)
                       (setf (pgc-next c) (mod (+ (pgc-next c) 1) (+progs-entries+)) (pgc-evicted c) (+ (pgc-evicted c) 1)))))))
    (declare (type u32 found i))
    (setf *progs-evicted* (aref (pgc-handle c) i)
          (aref (pgc-address c) i) address (aref (pgc-prefix c) i) prefix (aref (pgc-key c) i) (logxor key stage)
          (aref (pgc-hash c) i) hash (aref (pgc-start c) i) start (aref (pgc-bytes c) i) bytes
          (aref (pgc-serial c) i) (texcache-range-now start bytes) (aref (pgc-handle c) i) handle (aref (pgc-mask c) i) mask
          (aref (pgc-extra c) i) extra (aref (pgc-corner c) i) 0)
    ;; diagnostics (civ6-80): stores per stage, and a ring of the last 8 stores' (stage, address, prefix, key)
    (when (< stage 6) (setf (aref (pgc-stage-stored c) stage) (+ (aref (pgc-stage-stored c) stage) 1)))
    (let ((ts (mod (pgc-tr-n c) 8)))
      (declare (type u32 ts))
      (setf (aref (pgc-tr-stage c) ts) stage (aref (pgc-tr-addr c) ts) address
            (aref (pgc-tr-prefix c) ts) prefix (aref (pgc-tr-key c) ts) key
            (pgc-tr-n c) (+ (pgc-tr-n c) 1)))
    (dotimes (u 20)
      (setf (aref (pgc-units c) (+ (* 20 i) u)) #xFFFFFFFF
            (aref (pgc-unit-bindless c) (+ (* 20 i) u)) 0))
    (dotimes (s 6)
      (when (= (aref (pgc-last c) s) i) (setf (aref (pgc-last c) s) (+progs-entries+))))
    (when (< stage 6) (setf (aref (pgc-last c) stage) i))
    (setf (pgc-gen c) (+ (pgc-gen c) 1))
    (if (= handle 0)
        (setf (pgc-failed c) (+ (pgc-failed c) 1))
        (setf (pgc-made c) (+ (pgc-made c) 1)))
    i))

(defun progs-gen () (pgc-gen *progs*))
(defun progs-handle (i) (declare (type u32 i)) (aref (pgc-handle *progs*) i))
(defun progs-mask (i) (declare (type u32 i)) (aref (pgc-mask *progs*) i))
(defun progs-extra (i) (declare (type u32 i)) (aref (pgc-extra *progs*) i))
(defun progs-corner (i) (declare (type u32 i)) (aref (pgc-corner *progs*) i))
(defun progs-set-corner (i mask)
  (declare (type u32 i mask))
  (setf (aref (pgc-corner *progs*) i) mask)
  nil)
(defun progs-start (i) (declare (type u32 i)) (aref (pgc-start *progs*) i))
(defun progs-bytes (i) (declare (type u32 i)) (aref (pgc-bytes *progs*) i))
(defun progs-unit (i u) (declare (type u32 i u)) (aref (pgc-units *progs*) (+ (* 20 i) u)))
(defun progs-set-unit (i u word)
  (declare (type u32 i u word))
  (setf (aref (pgc-units *progs*) (+ (* 20 i) u)) word)
  nil)
(defun progs-unit-bindless (i u) (declare (type u32 i u)) (aref (pgc-unit-bindless *progs*) (+ (* 20 i) u)))
(defun progs-set-unit-bindless (i u tag)
  (declare (type u32 i u) (type u64 tag))
  (setf (aref (pgc-unit-bindless *progs*) (+ (* 20 i) u)) tag)
  nil)

(defun progs-say ()
  (let ((c *progs*))
    (host-write-string "present: programs ") (host-write-udec (pgc-count c))
    (host-write-string " of ") (host-write-udec (+progs-entries+))
    (host-write-string ", made ") (host-write-udec (pgc-made c))
    (host-write-string ", failed ") (host-write-udec (pgc-failed c))
    (host-write-string ", hits ") (host-write-udec (pgc-hits c))
    (host-write-string ", written over ") (host-write-udec (pgc-written c))
    (host-write-string ", taken over ") (host-write-udec (pgc-evicted c))
    (host-newline))
  nil)

(defun progs-say-detail ()
  "PROGS-SAY's line plus the diagnostics (civ6-80): lookups / misses / checks and their hash mismatches
   (the only check failures; range-invalid is a diagnostic), then stores per stage, then a ring of the
   last 8 stores in time order (oldest first)"
  (progs-say)
  (let ((c *progs*))
    (host-write-string "present: progs lookups ") (host-write-udec (pgc-lookups c))
    (host-write-string ", misses ") (host-write-udec (pgc-find-miss c))
    (host-write-string ", checks ") (host-write-udec (pgc-checked c))
    (host-write-string ", range invalid ") (host-write-udec (pgc-range-bad c))
    (host-write-string ", hash mismatch ") (host-write-udec (pgc-hash-bad c))
    (host-newline)
    (host-write-string "present: progs stores by stage 0..5 ")
    (dotimes (s 6)
      (when (> s 0) (host-write-string " "))
      (host-write-udec (aref (pgc-stage-stored c) s)))
    (host-newline)
    (let* ((n (pgc-tr-n c)) (start (if (< n 8) 0 (mod n 8))) (first (if (< n 8) 0 (- n 8))))
      (declare (type u32 n start first))
      (dotimes (j (if (< n 8) n 8))
        (let ((slot (mod (+ start j) 8)) (num (+ first j)))
          (declare (type u32 slot num))
          (host-write-string "present: progs tr ") (host-write-udec num)
          (host-write-string ": stage ") (host-write-udec (aref (pgc-tr-stage c) slot))
          (host-write-string " at 0x") (host-write-hex (aref (pgc-tr-addr c) slot) 10)
          (host-write-string " prefix 0x") (host-write-hex (aref (pgc-tr-prefix c) slot) 10)
          (host-write-string " key 0x") (host-write-hex (aref (pgc-tr-key c) slot) 10)
          (host-newline)))))
  nil)
