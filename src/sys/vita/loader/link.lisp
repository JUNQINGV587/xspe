;;;; link.lisp - binding every loaded module's imports: a loaded module's export first, else the HLE, else unknown.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; A module's import table lists, for each library it imports from, the
;;;; library's NID and name, and its functions' and variables' NIDs. Its
;;;; entries are #x34 bytes (the older layout, with TLS variables, which every
;;;; game of the SDK's first years has) or #x24 [VITATOOLCHAIN sce-elf.h,
;;;; sce_module_imports_raw and _short_raw]. Each function has a stub in the
;;;; module's text, which the console's loader fills with a jump to the
;;;; export it resolves to; here the same: MOVW and MOVT of the target into
;;;; R12, then BX R12 (A32, or Thumb for a stub whose address has bit 0), as
;;;; Vita3K's loader writes them [VITA3K src/modules/... relocation of stubs; a
;;;; reference for facts]. The target, in this order:
;;;;
;;;;   1. a loaded module's export of the same library NID and NID (LLE): the
;;;;      modules a game ships run as guest code, as the console runs them, and
;;;;      an import of theirs never reaches the HLE (README.md, "LLE or HLE");
;;;;   2. the HLE (hle-resolve, its hook: -1 without the HLE area): the thunk of
;;;;      its function, where no code is fetched (cpu.lisp);
;;;;   3. an unknown import's thunk, one for each library NID and NID, which logs
;;;;      it and returns 0.
;;;;
;;;; A module loaded after the start (link-late: sceKernelLoadStartModule's)
;;;; has its imports bound the same way; then the other modules' imports of a
;;;; library it exports are bound to it, as the console's loader binds them
;;;; when the exporting module comes.
;;;;
;;;; A variable import has a table of references (a header word, #x40 with
;;;; the count from bit 7, then two words a reference: format 1 with the
;;;; patched segment, the relocation code and the addend, and the offset in
;;;; the segment), each relocated to the variable's address plus its addend
;;;; [SCARLETNX image.c, variable_references]. The address: a loaded module's
;;;; export of it, else the HLE's (hle-variable, its hook: 0 without the HLE),
;;;; else a zeroed slot in the kernel's data.

(in-package :sys.vita)

(defconstant +kit-thunks+ 16)          ; the kit's own (cpu.lisp)
(defconstant +hle-max+ 4096)           ; the HLE functions' thunks follow
(defconstant +unk-first+ (+ +kit-thunks+ +hle-max+))
(defconstant +unk-max+ 4096)           ; the unknown imports' thunks follow
(defconstant +kvar-base+ (+ +kdata-base+ #x200000))   ; unknown variables' slots, 256 bytes each
(defconstant +kvar-max+ 1024)

(declaim (type u32 *imp-count* *link-lle* *link-hle* *link-unknown* *var-lle* *var-hle* *var-unknown*
               *unk-count* *kvar-count* *link-error*)
         (type (simple-array u32 (4096)) *unk-nid* *unk-lib* *unk-libname* *unk-calls*)
         (type (simple-array u8 (4096)) *unk-module*))
(defparameter *imp-count* 0)
(defparameter *link-lle* 0)
(defparameter *link-hle* 0)
(defparameter *link-unknown* 0)
(defparameter *var-lle* 0)
(defparameter *var-hle* 0)
(defparameter *var-unknown* 0)
(defparameter *unk-count* 0)
(defparameter *kvar-count* 0)
(defparameter *link-error* 0)
(defparameter *unk-nid* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *unk-lib* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *unk-libname* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *unk-calls* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *unk-module* (make-array 4096 :element-type 'u8 :initial-element 0))

;; the HLE's hooks (hle/hle.lisp defines them again in hle mode): the index of the HLE function of
;; library LIB's NID, -1 when it has none; the address of the variable of LIB's NID, 0 when none
(declaim (notinline hle-resolve hle-variable))
(defun hle-resolve (lib nid)
  (declare (type u32 lib nid) (ignorable lib nid))
  -1)
(defun hle-variable (lib nid)
  (declare (type u32 lib nid) (ignorable lib nid))
  0)

(defun export-find (lib nid kind)
  "the export of library LIB's NID of KIND (function or variable) -> its index, or -1"
  (declare (type u32 lib nid kind))
  (let ((r -1))
    (declare (type (signed-byte 32) r))
    (dotimes (e *exp-count*)
      (when (and (< r 0) (= (aref *exp-nid* e) nid) (= (aref *exp-lib* e) lib) (= (aref *exp-kind* e) kind))
        (setq r e)))
    r))

(defun stub-write (stub target)
  "fill the import stub at STUB (bit 0: Thumb) with a jump to TARGET: MOVW R12, MOVT R12, BX R12"
  (declare (type u32 stub target))
  (let ((lo (logand target #xFFFF)) (hi (ash target -16)))
    (if (= (logand stub 1) 0)
        (progn
          (mem-write 32 stub (logior #xE300C000 (ash (ash lo -12) 16) (logand lo #xFFF)) :le)
          (mem-write 32 (+ stub 4) (logior #xE340C000 (ash (ash hi -12) 16) (logand hi #xFFF)) :le)
          (mem-write 32 (+ stub 8) #xE12FFF1C :le))
        (let ((s (logand stub #xFFFFFFFE)))
          ;; T32 MOVW/MOVT: imm16 = imm4:i:imm3:imm8; then T16 BX R12
          (mem-write 16 s (logior #xF240 (ldb (byte 4 12) lo) (ash (ldb (byte 1 11) lo) 10)) :le)
          (mem-write 16 (+ s 2) (logior (ash (ldb (byte 3 8) lo) 12) #x0C00 (logand lo #xFF)) :le)
          (mem-write 16 (+ s 4) (logior #xF2C0 (ldb (byte 4 12) hi) (ash (ldb (byte 1 11) hi) 10)) :le)
          (mem-write 16 (+ s 6) (logior (ash (ldb (byte 3 8) hi) 12) #x0C00 (logand hi #xFF)) :le)
          (mem-write 16 (+ s 8) #x4760 :le))))
  nil)

(defun unknown-thunk (m lib name nid)
  "the thunk of the unknown import LIB's NID (NAME the library's name), one for each -> its address"
  (declare (type u32 m lib name nid))
  (let ((j *unk-count*))
    (declare (type u32 j))
    (dotimes (k *unk-count*)
      (when (and (= j *unk-count*) (= (aref *unk-nid* k) nid) (= (aref *unk-lib* k) lib)) (setq j k)))
    (when (and (= j *unk-count*) (< j +unk-max+))
      (setf (aref *unk-nid* j) nid (aref *unk-lib* j) lib (aref *unk-libname* j) name (aref *unk-module* j) m
            (aref *unk-calls* j) 0)
      (setq *unk-count* (+ j 1)))
    (+ +thunk-base+ (* 16 (+ +unk-first+ (min j (- +unk-max+ 1)))))))

(defun say-import (m lib name nid how target)
  "--log 2: module M's import of NID from library LIB (NAME), bound HOW to TARGET"
  (declare (type u32 m lib name nid how target) (ignorable lib))
  (when (>= *fmt-verbose* 2)
    (host-write-string "vita: ")
    (host-write-bytes (aref *mod-name* m) (cstr-len (aref *mod-name* m) 27))
    (host-write-string " imports ")
    (host-write-bytes name (cstr-len name 64))
    (host-write-string "::")
    (vnid-say-name nid)
    (host-write-string (case how (0 " -> module " ) (1 " -> HLE ") (t " -> unknown ")))
    (host-write-hex target 8)
    (host-newline))
  nil)

(defun variable-address (m lib nid)
  "the address module M's import of variable LIB's NID resolves to"
  (declare (type u32 m lib nid) (ignorable m))
  (let ((e (export-find lib nid +exp-variable+)))
    (if (>= e 0)
        (progn (setq *var-lle* (+ *var-lle* 1)) (aref *exp-addr* e))
        (let ((h (hle-variable lib nid)))
          (if (/= h 0)
              (progn (setq *var-hle* (+ *var-hle* 1)) h)
              (let ((slot (+ +kvar-base+ (* 256 (min *kvar-count* (- +kvar-max+ 1))))))
                (setq *var-unknown* (+ *var-unknown* 1) *kvar-count* (+ *kvar-count* 1))
                (guest-zero slot 256)
                (say 1 "vita: unknown variable " (hex lib 8) "::" (hex nid 8) " at " (hex slot 8))
                slot))))))

(defun variable-refs (m refs addr)
  "relocate module M's references (the table at REFS) to the variable at ADDR"
  (declare (type u32 m refs addr))
  (let* ((h (mem-read 32 refs :le)) (count (ldb (byte 17 7) h)) (first 16))
    (declare (type u32 first))
    (dotimes (i 16) (when (and (= first 16) (/= (aref *modseg-base* (+ (* m 16) i)) 0)) (setq first i)))
    (if (or (/= (logand h #x7F) #x40) (= first 16))
        (setq *link-error* 1)
        (dotimes (i count)
          (let* ((kind (mem-read 32 (+ refs 4 (* 8 i)) :le)) (off (mem-read 32 (+ refs 8 (* 8 i)) :le))
                 (patch (ldb (byte 4 4) kind)) (seg (if (/= (aref *modseg-base* (+ (* m 16) patch)) 0) patch first)))
            (if (/= (logand kind 15) 1)
                (setq *link-error* 1)
                (relocate-at (ldb (byte 8 8) kind) (wrap 32 (+ (aref *modseg-base* (+ (* m 16) seg)) off))
                             (wrap 32 (+ addr (ash kind -16))) 0)))))
    nil))

(defun link-module (m)
  "bind module M's imports"
  (declare (type u32 m))
  (let ((p (aref *mod-imp-top* m)) (end (aref *mod-imp-end* m)))
    (declare (type u32 p end))
    (loop while (and (< p end) (= *link-error* 0)) do
      (let* ((size (mem-read 16 p :le)) (long (= size #x34))
             (nf (mem-read 16 (+ p 6) :le))
             (nv (if long (mem-read 16 (+ p 8) :le) (mem-read 32 (+ p 8) :le)))
             (lib (mem-read 32 (+ p (if long 16 12)) :le))
             (name (mem-read 32 (+ p (if long 20 16)) :le))
             (fnids (mem-read 32 (+ p (if long 28 20)) :le))
             (fents (mem-read 32 (+ p (if long 32 24)) :le))
             (vnids (mem-read 32 (+ p (if long 36 28)) :le))
             (vents (mem-read 32 (+ p (if long 40 32)) :le)))
        (declare (type u32 size nf nv lib name fnids fents vnids vents))
        (if (and (/= size #x34) (/= size #x24))
            (progn (say 0 "vita: bad import table entry at " (hex p 8)) (setq *link-error* 1))
            (progn
              (dotimes (i nf)
                (let* ((nid (mem-read 32 (+ fnids (* 4 i)) :le)) (stub (mem-read 32 (+ fents (* 4 i)) :le))
                       (e (export-find lib nid +exp-function+)) (h (if (>= e 0) -1 (hle-resolve lib nid)))
                       (how (cond ((>= e 0) 0) ((>= h 0) 1) (t 2)))
                       (target (case how
                                 (0 (aref *exp-addr* e))
                                 (1 (+ +thunk-base+ (* 16 (+ +kit-thunks+ h))))
                                 (t (unknown-thunk m lib name nid)))))
                  (declare (type u32 nid stub target how))
                  (case how
                    (0 (setq *link-lle* (+ *link-lle* 1)))
                    (1 (setq *link-hle* (+ *link-hle* 1)))
                    (t (setq *link-unknown* (+ *link-unknown* 1))))
                  (setq *imp-count* (+ *imp-count* 1))
                  (say-import m lib name nid how target)
                  (stub-write stub target)))
              (dotimes (i nv)
                (let ((nid (mem-read 32 (+ vnids (* 4 i)) :le)) (refs (mem-read 32 (+ vents (* 4 i)) :le)))
                  (variable-refs m refs (variable-address m lib nid))))
              (setq p (+ p size))))))
    nil))

(defun relink-to (k m)
  "module K's function imports that module M exports: bound to M's exports"
  (declare (type u32 k m))
  (let ((p (aref *mod-imp-top* k)) (end (aref *mod-imp-end* k)))
    (declare (type u32 p end))
    (loop while (< p end) do
      (let* ((size (mem-read 16 p :le)) (long (= size #x34)) (nf (mem-read 16 (+ p 6) :le))
             (lib (mem-read 32 (+ p (if long 16 12)) :le))
             (fnids (mem-read 32 (+ p (if long 28 20)) :le)) (fents (mem-read 32 (+ p (if long 32 24)) :le)))
        (declare (type u32 size nf lib fnids fents))
        (if (and (/= size #x34) (/= size #x24))
            (setq p end)
            (progn
              (dotimes (i nf)
                (let ((e (export-find lib (mem-read 32 (+ fnids (* 4 i)) :le) +exp-function+)))
                  (when (and (>= e 0) (= (aref *exp-module* e) m))
                    (stub-write (mem-read 32 (+ fents (* 4 i)) :le) (aref *exp-addr* e)))))
              (setq p (+ p size)))))))
  nil)

(defun link-late (m)
  "bind module M, loaded after the others: its imports, then theirs of what it exports -> FMT-OK or
   FMT-E-FORMAT"
  (declare (type u32 m))
  (setq *link-error* 0)
  (link-module m)
  (dotimes (k *mod-count*) (unless (= k m) (relink-to k m)))
  (if (= *link-error* 0) fmt-ok fmt-e-format))

(defun link-all ()
  "bind every loaded module's imports -> FMT-OK, or FMT-E-FORMAT for a table this loader can't read"
  (setq *imp-count* 0 *link-lle* 0 *link-hle* 0 *link-unknown* 0 *var-lle* 0 *var-hle* 0 *var-unknown* 0
        *unk-count* 0 *kvar-count* 0 *link-error* 0)
  (dotimes (m *mod-count*) (link-module m))
  (if (= *link-error* 0) fmt-ok fmt-e-format))
