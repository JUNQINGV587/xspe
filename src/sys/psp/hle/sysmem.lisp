;;;; sysmem.lisp - the user memory partition: SysMemUserForUser's blocks and the kernel's stacks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; One partition, the RAM from the program's end to the top: the low blocks
;;;; taken upward from the program's end, the high ones and the threads' stacks
;;;; downward from its top; nothing given back yet. A block's UID is its address.

(in-package :sys.psp)

(declaim (type u32 *mem-low* *mem-high*))
(defparameter *mem-low* 0)
(defparameter *mem-high* 0)

;; SIZE bytes of the user partition, from below (LOW 1) or from the top -> the address, 0 when none is left
(defun user-alloc (size low)
  (declare (type u32 size low))
  (let ((n (logand (+ size 255) #xFFFFFF00)))
    (if (> (+ *mem-low* n) *mem-high*)
        0
        (if (= low 1)
            (let ((a *mem-low*)) (setq *mem-low* (+ *mem-low* n)) a)
            (progn (setq *mem-high* (- *mem-high* n)) *mem-high*)))))

(defphle #xA291F107 "sceKernelMaxFreeMemSize" () (- *mem-high* *mem-low*))
(defphle #xF919F628 "sceKernelTotalFreeMemSize" () (- *mem-high* *mem-low*))
(defphle #x237DBD4F "sceKernelAllocPartitionMemory" (part name type size addr)
  (let ((a (user-alloc size (if (= type 1) 0 1))))
    (if (= a 0) +sce-error-memblock-alloc-failed+ a)))
(defphle #xB6D61D02 "sceKernelFreePartitionMemory" (uid) 0)
(defphle #x9D9A5BA1 "sceKernelGetBlockHeadAddr" (uid) uid)
;; the firmware version a 6.60 console answers [PPSSPP]
(defphle #x3FC9AE6A "sceKernelDevkitVersion" () #x06060010)
(defphle #xFC114573 "sceKernelGetCompiledSdkVersion" () 0)
