;;;; sysmem.lisp - the user memory partition: SysMemUserForUser's blocks and the kernel's stacks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One partition, the RAM from the program's end to the top, in 256-byte units:
;;;; a low block is the start of the lowest free run that holds it, a high one (and
;;;; a thread's stack) the end of the highest; a block given back merges with the
;;;; free runs beside it ([PPSSPP] BlockAllocator, read for facts: its 256-byte
;;;; grain, first fit from either end; [PSPAUTOTESTS] threads/fpl/fpl takes a block
;;;; back and finds the pool made next at its address). A block's UID is its address.

(in-package :sys.psp)

;; the partition's runs in address order: start, size, taken
(defconstant +mb-max+ 4096)
(def-th-array *mb-start* (unsigned-byte 32) 4096)
(def-th-array *mb-size* (unsigned-byte 32) 4096)
(def-th-array *mb-used* (unsigned-byte 8) 4096)
(declaim (type u32 *mb-count*))
(defparameter *mb-count* 0)

;; the partition from LOW to HIGH, all of it free
(defun mb-init (low high)
  (declare (type u32 low high))
  (setf (aref *mb-start* 0) low (aref *mb-size* 0) (- high low) (aref *mb-used* 0) 0)
  (setq *mb-count* 1)
  nil)

;; run I split at OFFSET bytes into two runs, both free -> 1, or 0 when the table is full
(defun mb-split (i offset)
  (declare (type u32 i offset))
  (if (>= *mb-count* +mb-max+)
      0
      (progn
        (let ((j *mb-count*))
          (loop while (> j (+ i 1)) do
            (setf (aref *mb-start* j) (aref *mb-start* (- j 1)) (aref *mb-size* j) (aref *mb-size* (- j 1))
                  (aref *mb-used* j) (aref *mb-used* (- j 1)))
            (setq j (- j 1))))
        (setf (aref *mb-start* (+ i 1)) (+ (aref *mb-start* i) offset)
              (aref *mb-size* (+ i 1)) (- (aref *mb-size* i) offset) (aref *mb-used* (+ i 1)) 0
              (aref *mb-size* i) offset)
        (setq *mb-count* (+ *mb-count* 1))
        1)))

;; run I+1 merged into run I
(defun mb-merge (i)
  (declare (type u32 i))
  (setf (aref *mb-size* i) (+ (aref *mb-size* i) (aref *mb-size* (+ i 1))))
  (let ((j (+ i 1)))
    (loop while (< (+ j 1) *mb-count*) do
      (setf (aref *mb-start* j) (aref *mb-start* (+ j 1)) (aref *mb-size* j) (aref *mb-size* (+ j 1))
            (aref *mb-used* j) (aref *mb-used* (+ j 1)))
      (setq j (+ j 1))))
  (setq *mb-count* (- *mb-count* 1))
  nil)

;; SIZE bytes of the user partition, from below (LOW 1) or from the top -> the address, 0 when none is left
(defun user-alloc (size low)
  (declare (type u32 size low))
  (if (> size #xFFFFFF00)
      0
      (let ((n (logand (+ size 255) #xFFFFFF00)) (k -1))
        (declare (type (signed-byte 32) k))
        (dotimes (i *mb-count*)
          (when (and (= (aref *mb-used* i) 0) (>= (aref *mb-size* i) n) (or (= low 0) (< k 0))) (setq k i)))
        (cond ((< k 0) 0)
              ((= (aref *mb-size* k) n) (setf (aref *mb-used* k) 1) (aref *mb-start* k))
              ((= low 1) (if (= (mb-split k n) 0) 0 (progn (setf (aref *mb-used* k) 1) (aref *mb-start* k))))
              (t (if (= (mb-split k (- (aref *mb-size* k) n)) 0)
                     0
                     (progn (setf (aref *mb-used* (+ k 1)) 1) (aref *mb-start* (+ k 1)))))))))

;; the block at A given back -> 1, or 0 when no block starts there
(defun user-free (a)
  (declare (type u32 a))
  (let ((k -1))
    (declare (type (signed-byte 32) k))
    (dotimes (i *mb-count*) (when (and (= (aref *mb-used* i) 1) (= (aref *mb-start* i) a)) (setq k i)))
    (if (< k 0)
        0
        (progn
          (setf (aref *mb-used* k) 0)
          (when (and (< (+ k 1) *mb-count*) (= (aref *mb-used* (+ k 1)) 0)) (mb-merge k))
          (when (and (> k 0) (= (aref *mb-used* (- k 1)) 0)) (mb-merge (- k 1)))
          1))))

(defun mb-free-total ()
  (let ((n 0)) (dotimes (i *mb-count*) (when (= (aref *mb-used* i) 0) (setq n (+ n (aref *mb-size* i))))) n))
(defun mb-free-largest ()
  (let ((n 0)) (dotimes (i *mb-count*) (when (= (aref *mb-used* i) 0) (setq n (max n (aref *mb-size* i))))) n))

(defphle #xA291F107 "sceKernelMaxFreeMemSize" () (mb-free-largest))
(defphle #xF919F628 "sceKernelTotalFreeMemSize" () (mb-free-total))
(defphle #x237DBD4F "sceKernelAllocPartitionMemory" (part name type size addr)
  (let ((a (user-alloc size (if (= type 1) 0 1))))
    (if (= a 0) +sce-error-memblock-alloc-failed+ a)))
(defphle #xB6D61D02 "sceKernelFreePartitionMemory" (uid) (if (= (user-free uid) 1) 0 +sce-error-unknown-uid+))
(defphle #x9D9A5BA1 "sceKernelGetBlockHeadAddr" (uid) uid)
;; the firmware version a 6.60 console answers [PPSSPP]
(defphle #x3FC9AE6A "sceKernelDevkitVersion" () #x06060010)
(defphle #xFC114573 "sceKernelGetCompiledSdkVersion" () 0)
