;;;; cache4k.lisp - the VR4300's primary caches and CACHE (an LLE build's: a no-op in HLE).
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Translated from [AETHER64] src/cpu/cache.c (lines, fills, write-backs,
;;;; cpu_cache_op) and r4300.c (slow_load, slow_store); [VR4300UM] ch. 11
;;;; "Cache Memory". Loaded before mips1.lisp: the shared loads and stores
;;;; reach memory through the macros VR4300-CACHE-READn and -WRITEn in an
;;;; LLE build (state.lisp MIPS-MEM-BUS).
;;;;
;;;; A 16 KiB instruction cache of 32-byte lines and an 8 KiB data cache
;;;; of 16-byte lines, both direct mapped, indexed by the virtual address
;;;; (bits 13..5 and 12..4), tagged by the physical page. A cached store
;;;; changes only the line and makes it dirty: memory lags until the line
;;;; is written back (an eviction, CACHE), and what changes memory behind
;;;; the CPU (an uncached store, DMA) is not seen through a line already
;;;; there. State (state.lisp): mips-ictag and mips-dctag, one word per
;;;; line, the page (bits 31..2), dirty (bit 1, the data cache's), valid
;;;; (bit 0); mips-icdata (8 words a line) and mips-dcdata (4), the words
;;;; as memory holds them (big-endian values). TagLo (COP0 28) as CACHE's
;;;; tag operations see it: bits 27..8 the page, 7..6 the state (an
;;;; instruction line 2 when valid, a data line 3; a stored tag is valid by
;;;; bit 7). The dirty bit is not part of the tag: a fill and a write-back
;;;; clear it, a store sets it, and it survives an invalidation.
;;;;
;;;; LLE only (';; LLE:'), all of it: commercial games write back and
;;;; invalidate the caches as the hardware needs ([AETHER64]'s
;;;; --cpu-caches is off by default for that reason), so an HLE build
;;;; reaches memory directly and CACHE does nothing. Not described: the
;;;; cycles a miss costs.

(in-package :isa.mips)

;;; ---- the data cache ----------------------------------------------------------------

(defun vr4300-dwriteback (cpu i)
  "write data line I back to memory; its dirty bit cleared"
  (declare (type mips cpu) (type (unsigned-byte 16) i))
  (let* ((tag (aref (mips-dctag cpu) i))
         (base (logior (ash (ash tag -2) 12) (logand (* i 16) #xFFF))))
    (dotimes (k 4)
      (vr-phys-write 32 (+ base (* 4 k)) (aref (mips-dcdata cpu) (+ (* i 4) k))))
    (setf (aref (mips-dctag cpu) i) (logand tag (wrap 32 (lognot 2))))
    nil))

(defun vr4300-dfill (cpu i pa)
  "fill data line I from the line of memory holding PA: valid, clean"
  (declare (type mips cpu) (type (unsigned-byte 16) i) (type (unsigned-byte 32) pa))
  (let ((base (logand pa #xFFFFFFF0)))
    (dotimes (k 4)
      (setf (aref (mips-dcdata cpu) (+ (* i 4) k)) (vr-phys-read 32 (+ base (* 4 k)))))
    (setf (aref (mips-dctag cpu) i) (logior (ash (ash pa -12) 2) 1))
    nil))

(defun vr4300-dline (cpu va pa store)
  "the data line for the virtual address VA, physical PA, filled if it
   does not hold PA's page (the line it held written back first when
   dirty); dirty when STORE is 1: its index"
  (declare (type mips cpu) (type (unsigned-byte 64) va) (type (unsigned-byte 32) pa)
           (type (unsigned-byte 8) store))
  (let* ((i (ldb (byte 9 4) va)) (tag (aref (mips-dctag cpu) i)))
    (when (or (= (bit-at tag 0) 0) (/= (ash tag -2) (ash pa -12)))
      (when (= (logand tag 3) 3) (vr4300-dwriteback cpu i))
      (vr4300-dfill cpu i pa))
    (when (= store 1)
      (setf (aref (mips-dctag cpu) i) (logior (aref (mips-dctag cpu) i) 2)))
    i))

(defun vr4300-dread (cpu n pa)
  "an N-bit load at PA (translated last: mips-cached, mips-lastva), through
   the data cache when the address is cached"
  (declare (type mips cpu) (type (unsigned-byte 8) n) (type (unsigned-byte 32) pa))
  (if (= (mips-cached cpu) 0)
      (case n (8 (vr-phys-read 8 pa)) (16 (vr-phys-read 16 pa)) (32 (vr-phys-read 32 pa))
            (t (vr-phys-read 64 pa)))
      (let* ((i (vr4300-dline cpu (mips-lastva cpu) pa 0))
             (k (+ (* i 4) (ldb (byte 2 2) pa)))
             (w (aref (mips-dcdata cpu) k)))
        (case n
          (8 (ldb (byte 8 (* 8 (- 3 (wrap 2 pa)))) w))
          (16 (ldb (byte 16 (* 16 (- 1 (bit-at pa 1)))) w))
          (32 w)
          (t (logior (ash w 32) (aref (mips-dcdata cpu) (+ k 1))))))))

(defun vr4300-dwrite (cpu n pa v)
  "an N-bit store of V at PA, through the data cache when cached; for N 8
   and 16, V is the data lines (state.lisp SET-MEM-LANES), of which the
   line takes PA's lanes"
  (declare (type mips cpu) (type (unsigned-byte 8) n) (type (unsigned-byte 32) pa)
           (type (unsigned-byte 64) v))
  (if (= (mips-cached cpu) 0)
      (case n (8 (vr-phys-write 8 pa v)) (16 (vr-phys-write 16 pa v)) (32 (vr-phys-write 32 pa v))
            (t (vr-phys-write 64 pa v)))
      (let* ((i (vr4300-dline cpu (mips-lastva cpu) pa 1))
             (k (+ (* i 4) (ldb (byte 2 2) pa)))
             (d (mips-dcdata cpu)))
        (case n
          (8 (let ((s (* 8 (- 3 (wrap 2 pa))))) (setf (aref d k) (dpb (ldb (byte 8 s) v) (byte 8 s) (aref d k)))))
          (16 (let ((s (* 16 (- 1 (bit-at pa 1))))) (setf (aref d k) (dpb (ldb (byte 16 s) v) (byte 16 s) (aref d k)))))
          (32 (setf (aref d k) (wrap 32 v)))
          (t (setf (aref d k) (wrap 32 (ash v -32)) (aref d (+ k 1)) (wrap 32 v))))))
  nil)

;; what core's MEM and SET-MEM of an LLE build's VR4300 call (state.lisp
;; MIPS-MEM-BUS): in a DEFMIPS body, CPU bound
(defmacro vr4300-cache-read8 (a) `(wrap 8 (vr4300-dread cpu 8 ,a)))
(defmacro vr4300-cache-read16 (a) `(wrap 16 (vr4300-dread cpu 16 ,a)))
(defmacro vr4300-cache-read32 (a) `(wrap 32 (vr4300-dread cpu 32 ,a)))
(defmacro vr4300-cache-read64 (a) `(vr4300-dread cpu 64 ,a))
(defmacro vr4300-cache-write8 (a v) `(vr4300-dwrite cpu 8 ,a ,v))
(defmacro vr4300-cache-write16 (a v) `(vr4300-dwrite cpu 16 ,a ,v))
(defmacro vr4300-cache-write32 (a v) `(vr4300-dwrite cpu 32 ,a ,v))
(defmacro vr4300-cache-write64 (a v) `(vr4300-dwrite cpu 64 ,a ,v))

;;; ---- the instruction cache ---------------------------------------------------------

(defun vr4300-ifill (cpu i pa)
  "fill instruction line I from the line of memory holding PA"
  (declare (type mips cpu) (type (unsigned-byte 16) i) (type (unsigned-byte 32) pa))
  (let ((base (logand pa #xFFFFFFE0)))
    (dotimes (k 8)
      (setf (aref (mips-icdata cpu) (+ (* i 8) k)) (vr-phys-read 32 (+ base (* 4 k)))))
    (setf (aref (mips-ictag cpu) i) (logior (ash (ash pa -12) 2) 1))
    nil))

(defun vr4300-iread (cpu va pa)
  "the instruction word at the virtual address VA, physical PA, through
   the instruction cache"
  (declare (type mips cpu) (type (unsigned-byte 64) va) (type (unsigned-byte 32) pa))
  (let* ((i (ldb (byte 9 5) va)) (tag (aref (mips-ictag cpu) i)))
    (when (or (= (bit-at tag 0) 0) (/= (ash tag -2) (ash pa -12)))
      (vr4300-ifill cpu i pa))
    (aref (mips-icdata cpu) (+ (* i 8) (ldb (byte 3 2) pa)))))

;;; ---- CACHE ([AETHER64] cache.c cpu_cache_op) ---------------------------------------

(defun vr4300-cache-op (cpu op va)
  "CACHE operation OP (bits 1..0 the cache: 0 instruction, 1 data; bits
   4..2 what) at the virtual address VA (word aligned). Index operations
   act on the line VA selects; hit operations translate VA (a TLB
   exception raised) and act only when that line holds the page"
  (declare (type mips cpu) (type (unsigned-byte 8) op) (type (unsigned-byte 64) va))
  (let* ((what (ash op -2)) (taglo (aref (mips-cop0 cpu) 28))
         (pa (if (>= what 3) (vr4300-translate cpu va 0 1 va) 0))
         ;; the page an index operation leaves in the tag: VA's, when it has one
         (page (vr4300-vtop cpu va)))
    (when (= (mips-exc cpu) 0)
      (if (= (logand op 3) 0)
          (let* ((i (ldb (byte 9 5) va)) (tag (aref (mips-ictag cpu) i))
                 (hit (and (= (bit-at tag 0) 1) (= (ash tag -2) (ash pa -12)))))
            (case what
              (0 (setf (aref (mips-ictag cpu) i)                         ; index invalidate
                       (if (< page #x100000000) (ash (ash page -12) 2) (logand tag (wrap 32 (lognot 3))))))
              (1 (setf (aref (mips-cop0 cpu) 28)                         ; index load tag
                       (logior (ash (ash tag -2) 8) (if (= (bit-at tag 0) 1) #x80 0))))
              (2 (setf (aref (mips-ictag cpu) i)                         ; index store tag
                       (logior (ash (bit-field taglo 8 20) 2) (bit-at taglo 7))))
              (4 (when hit (setf (aref (mips-ictag cpu) i) (logand tag (wrap 32 (lognot 1))))))  ; hit invalidate
              (5 (vr4300-ifill cpu i pa))                                ; fill
              (6 (when hit                                               ; hit write back
                   (let ((base (logior (ash (ash tag -2) 12) (logand (* i 32) #xFFF))))
                     (dotimes (k 8)
                       (vr-phys-write 32 (+ base (* 4 k)) (aref (mips-icdata cpu) (+ (* i 8) k)))))))
              (t nil)))
          (when (= (logand op 3) 1)
            (let* ((i (ldb (byte 9 4) va)) (tag (aref (mips-dctag cpu) i))
                   (valid (= (bit-at tag 0) 1)) (dirty (= (bit-at tag 1) 1))
                   (hit (and valid (= (ash tag -2) (ash pa -12)))))
              (case what
                ;; index write back invalidate: a valid line written back if
                ;; dirty (and left dirty), its tag VA's page, invalid
                (0 (when valid
                     (when dirty (vr4300-dwriteback cpu i))
                     (setf (aref (mips-dctag cpu) i)
                           (logior (if (< page #x100000000) (ash (ash page -12) 2) (logand tag (wrap 32 (lognot 3))))
                                   (if dirty 2 0)))))
                (1 (setf (aref (mips-cop0 cpu) 28)                       ; index load tag
                         (logior (ash (ash tag -2) 8) (if valid #xC0 0))))
                (2 (setf (aref (mips-dctag cpu) i)                       ; index store tag (dirty kept)
                         (logior (ash (bit-field taglo 8 20) 2) (logand tag 2) (bit-at taglo 7))))
                ;; create dirty exclusive: on a miss the line is claimed
                ;; without reading memory, valid and clean
                (3 (unless hit
                     (when (and valid dirty) (vr4300-dwriteback cpu i))
                     (setf (aref (mips-dctag cpu) i) (logior (ash (ash pa -12) 2) 1))))
                (4 (when hit (setf (aref (mips-dctag cpu) i) (logand tag (wrap 32 (lognot 1))))))  ; hit invalidate
                (5 (when hit                                             ; hit write back invalidate
                     (when dirty (vr4300-dwriteback cpu i))
                     (setf (aref (mips-dctag cpu) i) (logand tag (wrap 32 (lognot 1))))))
                (6 (when (and hit dirty) (vr4300-dwriteback cpu i)))     ; hit write back
                (t nil))))))
    nil))

;; CACHE: "the address has to be word aligned, whatever the operation"
;; ([AETHER64] interp.c), and COP0 usable
(defmips cache (:only :vr4300) (:asm "cache" op (simm imm) rs) (:doc "Cache Operation")
  (build-case
    (:hle nil)
    ;; LLE: the caches' lines (commercial games write back and invalidate as the hardware needs)
    (t (with-cop 0
         (let ((va (vaddr rs imm)))
           (if (/= (wrap 2 va) 0)
               (vr4300-address-error cpu va 0)
               (vr4300-cache-op cpu op va)))))))
