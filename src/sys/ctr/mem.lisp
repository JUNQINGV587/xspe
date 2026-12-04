;;;; mem.lisp - the application's virtual map: page states, FCRAM's pages, and physical addresses as it sees them.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Guest memory is the core's flat space: a virtual address is where the
;;;; bytes are. What the kernel knows of each page is kept here, for the
;;;; SVCs that ask (QueryMemory, ControlMemory) and for the GPU, which works
;;;; on physical addresses:
;;;;
;;;;   * the page table: for each 4 KiB page below #x40000000, its state
;;;;     (QueryMemory's MemoryState: free, IO, static, code, private, shared,
;;;;     continuous, locked; Azahar's numbers, as [SCARLETNX
;;;;     src/3ds/kernel/kernel.c] reports them) and its permissions (read 1,
;;;;     write 2, execute 4). The flat space enforces neither: the guest's
;;;;     accesses are not checked against them.
;;;;   * FCRAM's pages: who has each (free, the linear heap, another
;;;;     mapping), and for a page of another mapping the virtual address it
;;;;     is at. The application's pages are the first *APP-SIZE* bytes of
;;;;     FCRAM; the services' blocks (HID's, GSP's) take pages after them.
;;;;
;;;; The linear heap maps FCRAM in order: physical #x20000000 + n is the
;;;; linear base + n. On the console every FCRAM page has that address too,
;;;; a heap page's as well: an alias, which the flat space cannot make. So the
;;;; linear heap's pages are given from the bottom of the application's
;;;; region, and the other mappings' (code, stack, heap) from its top down,
;;;; where the linear heap reaches last; a physical address of one of those
;;;; is at the virtual address it was mapped at (CTR-PADDR->VADDR). The
;;;; console's kernel takes the heap's pages from wherever they are free
;;;; [SCARLETNX kernel.c, snx_ctr_kernel_memory]: this layout is the
;;;; machine's, for its want of aliases.

(in-package :sys.ctr)

;; little-endian guest accesses
(defmacro rd8 (a) `(mem-read 8 ,a :le))
(defmacro rd16 (a) `(mem-read 16 ,a :le))
(defmacro rd32 (a) `(mem-read 32 ,a :le))
(defmacro rd64 (a) `(mem-read 64 ,a :le))
(defmacro wr8 (a v) `(mem-write 8 ,a ,v :le))
(defmacro wr16 (a v) `(mem-write 16 ,a ,v :le))
(defmacro wr32 (a v) `(mem-write 32 ,a ,v :le))
(defmacro wr64 (a v) `(mem-write 64 ,a ,v :le))

;; QueryMemory's MemoryState
(defconstant +ms-free+ 0)
(defconstant +ms-io+ 2)
(defconstant +ms-static+ 3)
(defconstant +ms-code+ 4)
(defconstant +ms-private+ 5)
(defconstant +ms-shared+ 6)
(defconstant +ms-continuous+ 7)
(defconstant +ms-locked+ 11)
(defconstant +perm-r+ 1)
(defconstant +perm-w+ 2)
(defconstant +perm-x+ 4)

(defconstant +va-pages+ #x40000)              ; the pages below #x40000000
(defconstant +fc-pages+ #x8000)               ; FCRAM's pages
(defconstant +low-pages+ #x10000)             ; the pages below #x10000000: code, heap, stack

(declaim (type (simple-array u8 (#x40000)) *pg-state* *pg-perm*)
         (type (simple-array u16 (#x10000)) *pg-fc*)
         (type (simple-array u8 (#x8000)) *fc-owner*)
         (type (simple-array u32 (#x8000)) *fc-va*)
         (type u32 *linear-base* *app-size* *sys-size* *base-size* *fc-sys-next*))
(defparameter *pg-state* (make-array #x40000 :element-type 'u8 :initial-element 0))
(defparameter *pg-perm* (make-array #x40000 :element-type 'u8 :initial-element 0))
;; a page below #x10000000: 1 + the FCRAM page behind it, 0 for none
(defparameter *pg-fc* (make-array #x10000 :element-type 'u16 :initial-element 0))
;; FCRAM page: 0 free, 1 the linear heap's, 2 another mapping's (at *FC-VA*)
(defparameter *fc-owner* (make-array #x8000 :element-type 'u8 :initial-element 0))
(defparameter *fc-va* (make-array #x8000 :element-type 'u32 :initial-element 0))
(defparameter *linear-base* +linear-old+)
;; the APPLICATION, SYSTEM and BASE regions' sizes (the system mode's)
(defparameter *app-size* #x4000000)
(defparameter *sys-size* #x2C00000)
(defparameter *base-size* #x1400000)
(defparameter *fc-sys-next* 0)                ; the next FCRAM page for a service's block

(defconstant +fc-linear+ 1)
(defconstant +fc-other+ 2)

(defun mem-reset ()
  (dotimes (i +va-pages+) (setf (aref *pg-state* i) 0 (aref *pg-perm* i) 0))
  (dotimes (i +low-pages+) (setf (aref *pg-fc* i) 0))
  (dotimes (i +fc-pages+) (setf (aref *fc-owner* i) 0 (aref *fc-va* i) 0))
  (setq *fc-sys-next* (floor *app-size* +page+))
  nil)

(defun mem-set-mode (mode)
  "the Old 3DS's system MODE (the ExHeader's, the configuration page's APPMEMTYPE): the regions' sizes,
   and every page free again [3DBREW \"Memory layout\"]: 0 64 MiB for the application, 2 96, 3 80, 4 72,
   5 32 (another value: 0's)"
  (declare (type u32 mode))
  (setq *app-size* (case mode (2 #x6000000) (3 #x5000000) (4 #x4800000) (5 #x2000000) (t #x4000000))
        *base-size* #x1400000
        *sys-size* (- +fcram-size+ *app-size* #x1400000))
  (mem-reset))

;;; ---- the page table ------------------------------------------------------------------------------

(defun ctr-map (va size state perm)
  "the pages of [VA, VA + SIZE) mapped with STATE and PERM"
  (declare (type u32 va size state perm))
  (let ((p (ash va -12)) (n (ash (+ size #xFFF) -12)))
    (dotimes (i n)
      (when (< (+ p i) +va-pages+)
        (setf (aref *pg-state* (+ p i)) state (aref *pg-perm* (+ p i)) perm))))
  nil)

(defun ctr-unmap (va size)
  (declare (type u32 va size))
  (ctr-map va size +ms-free+ 0))

(defun ctr-protect (va size perm)
  (declare (type u32 va size perm))
  (let ((p (ash va -12)) (n (ash (+ size #xFFF) -12)))
    (dotimes (i n)
      (when (< (+ p i) +va-pages+) (setf (aref *pg-perm* (+ p i)) perm))))
  nil)

(defun ctr-page-state (va)
  (declare (type u32 va))
  (if (< (ash va -12) +va-pages+) (aref *pg-state* (ash va -12)) +ms-free+))

(defun ctr-page-perm (va)
  (declare (type u32 va))
  (if (< (ash va -12) +va-pages+) (aref *pg-perm* (ash va -12)) 0))

(defun ctr-range-free-p (va size)
  "T when no page of [VA, VA + SIZE) is mapped"
  (declare (type u32 va size))
  (let ((p (ash va -12)) (n (ash (+ size #xFFF) -12)) (ok t))
    (dotimes (i n)
      (when (or (>= (+ p i) +va-pages+) (/= (aref *pg-state* (+ p i)) +ms-free+)) (setq ok nil)))
    ok))

(defun ctr-range-mapped-p (va size)
  "T when every page of [VA, VA + SIZE) is mapped"
  (declare (type u32 va size))
  (let ((p (ash va -12)) (n (ash (+ (logand va #xFFF) size #xFFF) -12)) (ok t))
    (dotimes (i n)
      (when (or (>= (+ p i) +va-pages+) (= (aref *pg-state* (+ p i)) +ms-free+)) (setq ok nil)))
    ok))

;;; ---- FCRAM's pages ----------------------------------------------------------------------------------

(defun fc-used ()
  "the application's FCRAM in use, in bytes"
  (let ((n 0))
    (declare (type u32 n))
    (dotimes (i (floor *app-size* +page+)) (unless (= (aref *fc-owner* i) 0) (setq n (+ n 1))))
    (* n +page+)))

(defun fc-alloc (va size)
  "SIZE bytes of the application's FCRAM for the mapping at VA (below #x10000000), page by page from the
   region's top down -> 1, or 0 when there are not enough free pages (nothing taken)"
  (declare (type u32 va size))
  (let* ((n (ash (+ size #xFFF) -12)) (top (floor *app-size* +page+)) (free 0) (k 0) (i top))
    (declare (type u32 n top free k i))
    (dotimes (j top) (when (= (aref *fc-owner* j) 0) (setq free (+ free 1))))
    (if (< free n)
        0
        (progn
          (loop while (and (< k n) (> i 0))
                do (setq i (- i 1))
                   (when (= (aref *fc-owner* i) 0)
                     (let ((v (+ va (* k +page+))))
                       (setf (aref *fc-owner* i) +fc-other+ (aref *fc-va* i) v)
                       (when (< (ash v -12) +low-pages+) (setf (aref *pg-fc* (ash v -12)) (+ i 1))))
                     (setq k (+ k 1))))
          1))))

(defun fc-alloc-sys (size)
  "SIZE bytes of FCRAM past the application's region, for a service's block -> its physical address, 0 when
   none is left"
  (declare (type u32 size))
  (let ((n (ash (+ size #xFFF) -12)))
    (if (> (+ *fc-sys-next* n) +fc-pages+)
        0
        (let ((first *fc-sys-next*))
          (dotimes (i n) (setf (aref *fc-owner* (+ first i)) +fc-other+ (aref *fc-va* (+ first i)) 0))
          (setq *fc-sys-next* (+ first n))
          (+ +fcram-phys+ (* first +page+))))))

(defun fc-set-va (paddr size va)
  "the service's block of SIZE bytes at PADDR is mapped at VA"
  (declare (type u32 paddr size va))
  (let ((first (floor (- paddr +fcram-phys+) +page+)))
    (dotimes (i (ash (+ size #xFFF) -12))
      (when (< (+ first i) +fc-pages+) (setf (aref *fc-va* (+ first i)) (+ va (* i +page+))))))
  nil)

(defun fc-alloc-linear (va size)
  "SIZE bytes of the linear heap, at VA (0: the first free run from the bottom) -> its virtual address, 0
   when the run is taken or none is free"
  (declare (type u32 va size))
  (let* ((n (ash (+ size #xFFF) -12)) (top (floor *app-size* +page+))
         (first (if (= va 0) top (floor (- va *linear-base*) +page+))) (run 0))
    (declare (type u32 n top first run))
    (if (= va 0)
        (let ((i 0))
          (declare (type u32 i))
          (loop while (and (< i top) (>= first top))
                do (if (= (aref *fc-owner* i) 0)
                       (progn (setq run (+ run 1))
                              (when (= run n) (setq first (- (+ i 1) n))))
                       (setq run 0))
                   (setq i (+ i 1))))
        (dotimes (i n)
          (when (or (>= (+ first i) top) (/= (aref *fc-owner* (+ first i)) 0)) (setq first top))))
    (if (>= first top)
        0
        (progn
          (dotimes (i n) (setf (aref *fc-owner* (+ first i)) +fc-linear+ (aref *fc-va* (+ first i)) 0))
          (+ *linear-base* (* first +page+))))))

(defun fc-free (va size)
  "the FCRAM pages behind [VA, VA + SIZE) are free again"
  (declare (type u32 va size))
  (dotimes (i (ash (+ size #xFFF) -12))
    (let ((v (+ va (* i +page+))))
      (cond ((and (>= v *linear-base*) (< v (+ *linear-base* *app-size*)))
             (setf (aref *fc-owner* (floor (- v *linear-base*) +page+)) 0))
            ((< (ash v -12) +low-pages+)
             (let ((f (aref *pg-fc* (ash v -12))))
               (unless (= f 0)
                 (setf (aref *fc-owner* (- f 1)) 0 (aref *fc-va* (- f 1)) 0 (aref *pg-fc* (ash v -12)) 0)))))))
  nil)

;;; ---- physical addresses ----------------------------------------------------------------------------

(defun ctr-paddr->vaddr (paddr)
  "the virtual address where the application sees physical PADDR, 0 when it sees none: VRAM and DSP RAM at
   their fixed addresses, an FCRAM page of a mapping at that mapping's address, another FCRAM page in the
   linear heap"
  (declare (type u32 paddr))
  (cond ((and (>= paddr +vram-phys+) (< paddr (+ +vram-phys+ +vram-size+))) (+ +vram-base+ (- paddr +vram-phys+)))
        ((and (>= paddr +dspram-base+) (< paddr (+ +dspram-base+ +dspram-size+))) paddr)
        ((and (>= paddr +fcram-phys+) (< paddr (+ +fcram-phys+ +fcram-size+)))
         (let ((i (ash (- paddr +fcram-phys+) -12)))
           (cond ((and (= (aref *fc-owner* i) +fc-other+) (/= (aref *fc-va* i) 0))
                  (+ (aref *fc-va* i) (logand paddr #xFFF)))
                 ((< (- paddr +fcram-phys+) *app-size*) (+ *linear-base* (- paddr +fcram-phys+)))
                 (t 0))))
        (t 0)))

(defun ctr-vaddr->paddr (va)
  "the physical address behind virtual VA, 0 for none"
  (declare (type u32 va))
  (cond ((and (>= va *linear-base*) (< va (+ *linear-base* *app-size*))) (+ +fcram-phys+ (- va *linear-base*)))
        ((and (>= va +vram-base+) (< va (+ +vram-base+ +vram-size+))) (+ +vram-phys+ (- va +vram-base+)))
        ((and (>= va +dspram-base+) (< va (+ +dspram-base+ +dspram-size+))) va)
        ((< (ash va -12) +low-pages+)
         (let ((f (aref *pg-fc* (ash va -12))))
           (if (= f 0) 0 (+ +fcram-phys+ (* (- f 1) +page+) (logand va #xFFF)))))
        (t
         ;; a service's block, mapped in the shared area: its pages say where
         (let ((r 0))
           (declare (type u32 r))
           (dotimes (i +fc-pages+)
             (when (and (= r 0) (= (aref *fc-owner* i) +fc-other+) (= (aref *fc-va* i) (logand va #xFFFFF000)))
               (setq r (+ +fcram-phys+ (* i +page+) (logand va #xFFF)))))
           r))))
