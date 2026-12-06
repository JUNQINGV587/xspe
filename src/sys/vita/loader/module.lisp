;;;; module.lisp - loading a Vita module: its segments, its relocations, its module info and its exports.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; (module-load path len origin) reads the host file named by the LEN bytes
;;;; at PATH (a SELF or an ELF, self.lisp) and places it in guest memory -> the
;;;; module's index, or a negative FMT-E- code. A fixed-address module
;;;; (ET_SCE_EXEC: a game's eboot.bin) goes at its own addresses; a
;;;; relocatable one (ET_SCE_RELEXEC: a .suprx, homebrew) at ORIGIN, its
;;;; segments keeping their places relative to the first, and its PT_SCE_RELA
;;;; streams applied (reloc.lisp). Each PT_LOAD segment's FILESZ bytes are
;;;; copied and the rest of its MEMSZ zeroed.
;;;;
;;;; The module info (sceModuleInfo, #x5C bytes) is in the segment the top two
;;;; bits of e_entry name, at the offset its other bits give: attributes and
;;;; version, the name (27 bytes), then offsets from that segment's base: the
;;;; export table (#x24, #x28), the import table (#x2C, #x30), the
;;;; thread-local data (#x38 its image, #x3C its file size, #x40 its size),
;;;; module_start (#x44) and module_stop (#x48), 0 or all ones when none
;;;; [VITADEVWIKI "SCE ELF"; VITATOOLCHAIN sce-elf.h, sce_module_info].
;;;;
;;;; The export table's entries (#x20 bytes: size, version, attributes, the
;;;; function count, the variable count, the TLS variable count, the library
;;;; NID, its name, the NID table, the entry table) are read into the export
;;;; table here, every module's in one; the NIDs of module_start, module_stop
;;;; and the process parameters in the module's own unnamed library give them.
;;;; The imports are bound when every module is loaded (link.lisp).

(in-package :sys.vita)

(defconstant +max-modules+ 16)
(defconstant +max-exports+ 8192)

;; the NIDs of the module's own exports
(defconstant +nid-module-start+ #x935CD196)
(defconstant +nid-module-stop+ #x79F8E492)
(defconstant +nid-module-info+ #x6C2224BA)
(defconstant +nid-process-param+ #x70FBA1E7)

;; the module table: one row per module, a column per field
(defmacro define-module-table (&rest names)
  `(progn
     (declaim (type (simple-array u32 (,+max-modules+)) ,@names))
     ,@(mapcar (lambda (n) `(defparameter ,n (make-array ,+max-modules+ :element-type 'u32 :initial-element 0)))
               names)))

(define-module-table
  *mod-base* *mod-end* *mod-type* *mod-info* *mod-name* *mod-start* *mod-stop* *mod-procparam*
  *mod-exp-top* *mod-exp-end* *mod-imp-top* *mod-imp-end* *mod-tls-image* *mod-tls-filesz* *mod-tls-memsz*
  *mod-exp-first* *mod-exp-count* *mod-segs* *mod-started* *mod-ibase*)

(defmacro define-module-clear (&rest names)
  `(defun module-clear (m)
     (declare (type u32 m))
     (setf ,@(loop for n in names append `((aref ,n m) 0)))
     nil))

(define-module-clear
  *mod-base* *mod-end* *mod-type* *mod-info* *mod-name* *mod-start* *mod-stop* *mod-procparam*
  *mod-exp-top* *mod-exp-end* *mod-imp-top* *mod-imp-end* *mod-tls-image* *mod-tls-filesz* *mod-tls-memsz*
  *mod-exp-first* *mod-exp-count* *mod-segs* *mod-started* *mod-ibase*)

;; each module's program headers' load addresses (16 a module; 0: not loaded)
(declaim (type (simple-array u32 (256)) *modseg-base*))
(defparameter *modseg-base* (make-array 256 :element-type 'u32 :initial-element 0))

(declaim (type u32 *mod-count* *exp-count* *load-hash*))
(defparameter *mod-count* 0)
(defparameter *exp-count* 0)
(defparameter *load-hash* #x811C9DC5)    ; FNV-1a of every module's segments as placed

;; the export table: library NID, NID, address (a function's with its Thumb bit), kind, module
(defconstant +exp-function+ 0)
(defconstant +exp-variable+ 1)
(defconstant +exp-tls+ 2)
(declaim (type (simple-array u32 (8192)) *exp-lib* *exp-nid* *exp-addr*)
         (type (simple-array u8 (8192)) *exp-kind* *exp-module*))
(defparameter *exp-lib* (make-array 8192 :element-type 'u32 :initial-element 0))
(defparameter *exp-nid* (make-array 8192 :element-type 'u32 :initial-element 0))
(defparameter *exp-addr* (make-array 8192 :element-type 'u32 :initial-element 0))
(defparameter *exp-kind* (make-array 8192 :element-type 'u8 :initial-element 0))
(defparameter *exp-module* (make-array 8192 :element-type 'u8 :initial-element 0))

(defun module-reset ()
  (setq *mod-count* 0 *exp-count* 0 *rel-count* 0 *rel-error* 0 *load-hash* #x811C9DC5))

(defun image-top ()
  "the end of the highest segment of the modules loaded (the eboot's, above the others) -> its address"
  (let ((top 0))
    (declare (type u32 top))
    (dotimes (m *mod-count*) (setq top (max top (aref *mod-end* m))))
    top))

(defun hash-range (ea n)
  "*LOAD-HASH* over the N bytes at EA (FNV-1a)"
  (declare (type u32 ea n))
  (let ((h *load-hash*))
    (declare (type u32 h))
    (dotimes (i n) (setq h (wrap 32 (* (logxor h (mem-read 8 (+ ea i))) #x01000193))))
    (setq *load-hash* h)
    nil))

(defun info-field (m off)
  "module M's module info field at OFF, an offset from its segment's base, as an address (0: none)"
  (declare (type u32 m off))
  (let ((v (mem-read 32 (+ (aref *mod-info* m) off) :le)))
    (if (or (= v 0) (= v #xFFFFFFFF)) 0 (wrap 32 (+ (aref *mod-ibase* m) v)))))

(defun exports-read (m top end)
  "module M's export table [TOP, END) into the export table -> FMT-OK, or FMT-E-FORMAT"
  (declare (type u32 m top end))
  (let ((p top) (r fmt-ok))
    (declare (type u32 p) (type (signed-byte 32) r))
    (setf (aref *mod-exp-first* m) *exp-count*)
    (loop while (and (< p end) (= r fmt-ok)) do
      (let* ((size (mem-read 16 p :le)) (nf (mem-read 16 (+ p 6) :le)) (nv (mem-read 32 (+ p 8) :le))
             (nt (mem-read 32 (+ p 12) :le)) (lib (mem-read 32 (+ p 16) :le))
             (nids (mem-read 32 (+ p 24) :le)) (entries (mem-read 32 (+ p 28) :le)) (n (+ nf nv nt)))
        (declare (type u32 size nf nv nt lib nids entries n))
        (if (or (< size #x20) (> (+ *exp-count* n) +max-exports+))
            (setq r fmt-e-format)
            (progn
              (dotimes (i n)
                (let ((nid (mem-read 32 (+ nids (* 4 i)) :le)) (v (mem-read 32 (+ entries (* 4 i)) :le))
                      (e *exp-count*))
                  (setf (aref *exp-lib* e) lib (aref *exp-nid* e) nid (aref *exp-addr* e) v (aref *exp-module* e) m
                        (aref *exp-kind* e) (cond ((< i nf) +exp-function+) ((< i (+ nf nv)) +exp-variable+)
                                                  (t +exp-tls+)))
                  (setq *exp-count* (+ e 1))
                  (cond ((= nid +nid-module-start+) (setf (aref *mod-start* m) v))
                        ((= nid +nid-module-stop+) (setf (aref *mod-stop* m) v))
                        ((= nid +nid-process-param+) (setf (aref *mod-procparam* m) v)))))
              (setq p (+ p size))))))
    (setf (aref *mod-exp-count* m) (- *exp-count* (aref *mod-exp-first* m)))
    r))

(defun module-place (m origin)
  "place the image's PT_LOAD segments for module M at ORIGIN (a fixed module: its own addresses)
   -> FMT-OK or an error"
  (declare (type u32 m origin))
  (let ((n (img-phnum)) (first #xFFFFFFFF) (fixed (= (img-type) +et-sce-exec+)) (r fmt-ok) (lo #xFFFFFFFF) (hi 0))
    (declare (type u32 n first lo hi) (type (signed-byte 32) r))
    (dotimes (i 16)
      (setf (aref *seg-base* i) 0 (aref *seg-loaded* i) 0 (aref *seg-vaddr* i) 0 (aref *seg-vsize* i) 0
            (aref *modseg-base* (+ (* m 16) i)) 0))
    (dotimes (i n)
      (let ((ph (img-phdr i)))
        (when (= (guest-ref elf32-phdr type ph) +pt-load+)
          (setq first (min first (logand (guest-ref elf32-phdr vaddr ph) #xFFFFF000))))))
    (let ((at (if fixed first origin)))
      (dotimes (i n)
        (let ((ph (img-phdr i)))
          (when (and (= r fmt-ok) (= (guest-ref elf32-phdr type ph) +pt-load+))
            (let* ((va (guest-ref elf32-phdr vaddr ph)) (fs (guest-ref elf32-phdr filesz ph))
                   (ms (guest-ref elf32-phdr memsz ph)) (dst (wrap 32 (+ at (- va first)))) (src (img-segment i)))
              (declare (type u32 va fs ms dst src))
              (cond ((or (< ms fs) (= ms 0)) (setq r fmt-e-format))
                    ((= src 1) (setq r fmt-e-nokey))
                    ((and (= src 0) (> fs 0)) (setq r fmt-e-format))
                    (t
                     (guest-move dst src fs)
                     (guest-zero (+ dst fs) (- ms fs))
                     (setf (aref *seg-base* i) dst (aref *seg-loaded* i) 1 (aref *seg-vaddr* i) va
                           (aref *seg-vsize* i) ms (aref *modseg-base* (+ (* m 16) i)) dst)
                     (setf (aref *mod-segs* m) (+ (aref *mod-segs* m) 1))
                     (setq lo (min lo dst) hi (max hi (+ dst ms))))))))))
    (setf (aref *mod-base* m) lo (aref *mod-end* m) hi)
    r))

(defun module-load (path len origin)
  "load the module in the host file named by the LEN bytes at PATH, a relocatable one at ORIGIN ->
   its index, or a negative FMT-E- code"
  (declare (type u32 path len origin))
  (if (>= *mod-count* +max-modules+)
      fmt-e-space
      (let* ((f (file-read-stage path len)) (m *mod-count*)
             (r (if (= f 0) fmt-e-io (vita-image f *img-size*))))
        (declare (type (signed-byte 32) r))
        (when (and (= r fmt-ok) (/= (img-type) +et-sce-exec+) (/= (img-type) +et-sce-relexec+))
          (setq r fmt-e-unsupported))
        (module-clear m)
        (when (= r fmt-ok)
          (setf (aref *mod-type* m) (img-type))
          (setq r (module-place m origin)))
        ;; the relocations (a fixed module has none)
        (when (= r fmt-ok)
          (dotimes (i (img-phnum))
            (let ((ph (img-phdr i)))
              (when (and (= r fmt-ok) (= (guest-ref elf32-phdr type ph) +pt-sce-rela+))
                (let ((d (img-segment i)))
                  (setq r (if (< d 2) fmt-e-format (relocate-stream d (guest-ref elf32-phdr filesz ph)))))))))
        ;; the module info, in the segment e_entry's top bits name
        (when (= r fmt-ok)
          (let* ((e (img-entry)) (seg (ash e -30)))
            (if (or (>= seg (img-phnum)) (= (aref *seg-loaded* seg) 0))
                (setq r fmt-e-format)
                (let ((info (wrap 32 (+ (aref *seg-base* seg) (logand e #x3FFFFFFF)))))
                  ;; offsets in the module info are from its segment's base
                  (setf (aref *mod-info* m) info (aref *mod-name* m) (+ info 4)
                        (aref *mod-ibase* m) (aref *seg-base* seg))
                  (setf (aref *mod-exp-top* m) (info-field m #x24) (aref *mod-exp-end* m) (info-field m #x28)
                        (aref *mod-imp-top* m) (info-field m #x2C) (aref *mod-imp-end* m) (info-field m #x30))
                  (when (/= (mem-read 32 (+ info #x40) :le) 0)
                    (setf (aref *mod-tls-image* m) (info-field m #x38)
                          (aref *mod-tls-filesz* m) (mem-read 32 (+ info #x3C) :le)
                          (aref *mod-tls-memsz* m) (mem-read 32 (+ info #x40) :le)))
                  (setq r (exports-read m (aref *mod-exp-top* m) (aref *mod-exp-end* m)))
                  ;; module_start from the module info when no export gives it
                  (when (= (aref *mod-start* m) 0) (setf (aref *mod-start* m) (info-field m #x44)))))))
        ;; the hash of its segments as placed and relocated
        (when (= r fmt-ok)
          (dotimes (i 16)
            (when (/= (aref *seg-loaded* i) 0) (hash-range (aref *seg-base* i) (aref *seg-vsize* i))))
          (setq *mod-count* (+ m 1)))
        (if (= r fmt-ok) m r))))
