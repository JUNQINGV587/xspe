;;;; mem.lisp - the Xbox's RAM: its pages, the allocations on them, its second view at 80000000h.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; RAM is +RAM-PAGES+ pages of 4 KiB at physical 0 (params.lisp). Each
;;;; page is free or used. An allocation is a run of pages, recorded with its
;;;; first page, its size and its kind, so that a free or a size query finds
;;;; it by its address (*AL-* tables, +ALLOCS+ at most: one more is refused,
;;;; FULL). The kernel's calls (sys/xbox/kernel) allocate here; the loader
;;;; marks the program's pages; the kernel's own part and the GPU's instance
;;;; memory (RAM's top 2 MiB, params.lisp) and page 0 (a null pointer's) are
;;;; never given.
;;;;
;;;; (phys-alloc pages low high align top-down) -> the first page of a free
;;;; run of PAGES pages whose bytes lie in [LOW, HIGH], its first page a
;;;; multiple of ALIGN pages, the highest such run when TOP-DOWN is 1, else
;;;; the lowest; +NO-PAGE+ when there is none. (al-add first pages kind),
;;;; (al-find address) -> the allocation's slot holding ADDRESS (either
;;;; view) or -1, (al-free slot) the pages free again.
;;;;
;;;; The view at 80000000h is RAM's pages again (core's HOST-FMEM-ALIAS): the
;;;; machine shares RAM and aliases it once at boot, and again after a state
;;;; load (MEM-REALIAS).

(in-package :sys.xbox)

(defconstant +no-page+ #xFFFFFFFF)
(defconstant +allocs+ 4096)
;; the kinds of an allocation (the kernel's calls name them)
(defconstant +al-image+ 1)       ; the program, its headers and sections (the loader)
(defconstant +al-virtual+ 2)     ; NtAllocateVirtualMemory
(defconstant +al-contig+ 3)      ; MmAllocateContiguousMemory(Ex)
(defconstant +al-system+ 4)      ; MmAllocateSystemMemory, ExAllocatePool, the threads' stacks

(declaim (type (simple-array u8 (16384)) *page-used*)
         (type (simple-array u32 (4096)) *al-first* *al-pages*)
         (type (simple-array u8 (4096)) *al-kind*)
         (type u32 *pages-used* *al-count*))
(defparameter *page-used* (make-array 16384 :element-type 'u8 :initial-element 0))
(defparameter *al-first* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *al-pages* (make-array 4096 :element-type 'u32 :initial-element 0))
(defparameter *al-kind* (make-array 4096 :element-type 'u8 :initial-element 0))   ; 0: a free slot
(defparameter *pages-used* 0)
(defparameter *al-count* 0)

;; guest memory, little-endian
(defmacro rd8 (a) `(mem-read 8 (wrap 32 ,a) :le))
(defmacro rd16 (a) `(mem-read 16 (wrap 32 ,a) :le))
(defmacro rd32 (a) `(mem-read 32 (wrap 32 ,a) :le))
(defmacro rd64 (a) `(mem-read 64 (wrap 32 ,a) :le))
(defmacro wr8 (a v) `(mem-write 8 (wrap 32 ,a) (wrap 8 ,v) :le))
(defmacro wr16 (a v) `(mem-write 16 (wrap 32 ,a) (wrap 16 ,v) :le))
(defmacro wr32 (a v) `(mem-write 32 (wrap 32 ,a) (wrap 32 ,v) :le))
(defmacro wr64 (a v) `(mem-write 64 (wrap 32 ,a) (wrap 64 ,v) :le))

(defun phys-of (a)
  "the physical address of guest address A (either view of RAM)"
  (declare (type u32 a))
  (logand a +phys-mask+))

(defun mem-zero (a n)
  "N bytes at A set to 0"
  (declare (type u32 a n))
  (let ((i 0))
    (declare (type u32 i))
    (loop while (< (+ i 8) (+ n 1)) do (wr64 (+ a i) 0) (setq i (+ i 8)))
    (loop while (< i n) do (wr8 (+ a i) 0) (setq i (+ i 1))))
  nil)

(defun mem-realias ()
  "RAM at 80000000h as well: the view the contiguous memory is addressed by"
  (host-fmem-share 0 +ram-size+)
  (host-fmem-alias +ram-mirror+ 0 +ram-size+)
  nil)

(defun mem-reset ()
  "every page free but page 0 and the kernel's part; no allocation"
  (dotimes (i +ram-pages+) (setf (aref *page-used* i) 0))
  (dotimes (i +allocs+) (setf (aref *al-kind* i) 0))
  (setf (aref *page-used* 0) 1)
  (dotimes (i (floor (- +ram-size+ +kernel-phys+) +page+)) (setf (aref *page-used* (+ (floor +kernel-phys+ +page+) i)) 1))
  (setq *pages-used* (+ 1 (floor (- +ram-size+ +kernel-phys+) +page+)) *al-count* 0)
  nil)

(defun pages-free-p (first n)
  (declare (type u32 first n))
  (and (<= (+ first n) +ram-pages+)
       (dotimes (i n t) (unless (= (aref *page-used* (+ first i)) 0) (return nil)))))

(defun phys-alloc (pages low high align top-down)
  "the first page of a free run of PAGES pages within the bytes [LOW, HIGH], aligned to ALIGN pages,
   the highest when TOP-DOWN is 1 -> the page, or +NO-PAGE+"
  (declare (type u32 pages low high align top-down))
  (let* ((al (max 1 align)) (lo (* al (ceiling (floor low +page+) al)))
         (hi-end (min +ram-pages+ (+ 1 (floor (min high (- +ram-size+ 1)) +page+)))))
    (declare (type u32 al lo hi-end))
    (when (or (= pages 0) (> (+ lo pages) hi-end)) (return-from phys-alloc +no-page+))
    (if (= top-down 1)
        (let ((p (* al (floor (- hi-end pages) al))))
          (declare (type u32 p))
          (loop (when (pages-free-p p pages) (return p))
                (when (< p (+ lo al)) (return +no-page+))
                (setq p (- p al))))
        (let ((p lo))
          (declare (type u32 p))
          (loop (when (> (+ p pages) hi-end) (return +no-page+))
                (when (pages-free-p p pages) (return p))
                (setq p (+ p al)))))))

(defun pages-mark (first n v)
  (declare (type u32 first n) (type u8 v))
  (dotimes (i n)
    (unless (= (aref *page-used* (+ first i)) v)
      (setf (aref *page-used* (+ first i)) v)
      (setq *pages-used* (if (= v 1) (+ *pages-used* 1) (- *pages-used* 1)))))
  nil)

(defun al-add (first pages kind)
  "the PAGES pages from FIRST used, an allocation of KIND -> its slot, or -1 when the table is full"
  (declare (type u32 first pages) (type u8 kind))
  (dotimes (i +allocs+ -1)
    (when (= (aref *al-kind* i) 0)
      (setf (aref *al-first* i) first (aref *al-pages* i) pages (aref *al-kind* i) kind)
      (pages-mark first pages 1)
      (setq *al-count* (+ *al-count* 1))
      (return i))))

(defun al-find (a)
  "the slot of the allocation that holds guest address A (either view), or -1"
  (declare (type u32 a))
  (let ((p (floor (phys-of a) +page+)))
    (declare (type u32 p))
    (dotimes (i +allocs+ -1)
      (when (and (/= (aref *al-kind* i) 0) (>= p (aref *al-first* i))
                 (< p (+ (aref *al-first* i) (aref *al-pages* i))))
        (return i)))))

(defun al-free (slot)
  (declare (type u32 slot))
  (pages-mark (aref *al-first* slot) (aref *al-pages* slot) 0)
  (setf (aref *al-kind* slot) 0)
  (setq *al-count* (- *al-count* 1))
  nil)
