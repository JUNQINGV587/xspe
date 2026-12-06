;;;; dev.lisp - the SGX's device memory where the SGX is the build's GPU host: a block of its own.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Loaded only where the SGX is the GPU host (XSPE_GPU=sgx, the gpu-sgx switch). The memory the
;;;; GPU reads and writes (the programs, the vertex and index data, the colour surface) is not the
;;;; guest's: it is a block of the host's, mapped for the GPU. The maintainer chose (answer B) that
;;;; the reference keeps it as a separate array, not at a high address of the flat guest memory.
;;;;
;;;;   (sgx-dev-read8 a) ... (sgx-dev-read64 a)       a little-endian value at device address A
;;;;   (sgx-dev-write8 a v) ... (sgx-dev-write64 a v)
;;;;
;;;; They are the USSE's bus in such a build (USSE-MEM-BUS, state.lisp): the reference executor's
;;;; programs and GXP headers are read through them. On a Vita the block is memory that
;;;; sceKernelAllocMemBlock gives and sceGxmMapMemory maps for the GPU [VITAHEADERS psp2/gxm.h,
;;;; psp2/kernel/sysmem.h], read and written as plain memory: a Vita platform's build (none yet: no
;;;; Vita toolchain on this server) maps these to it. A device address is an offset in the block; 0 is never given
;;;; out, as SceGxm takes a null surface address as "no surface".

(in-package :isa.usse)

(defconstant +sgx-dev-bytes+ #x200000)
(defconstant +sgx-dev-mask+ #x1FFFFF)

(declaim (type (simple-array (unsigned-byte 8) (2097152)) *sgx-dev*))
(defvar *sgx-dev* (make-array 2097152 :element-type '(unsigned-byte 8) :initial-element 0))

(defun sgx-dev-read8 (a) (declare (type u32 a)) (aref *sgx-dev* (logand a +sgx-dev-mask+)))
(defun sgx-dev-read16 (a)
  (declare (type u32 a))
  (logior (sgx-dev-read8 a) (ash (sgx-dev-read8 (wrap 32 (+ a 1))) 8)))
(defun sgx-dev-read32 (a)
  (declare (type u32 a))
  (logior (sgx-dev-read16 a) (ash (sgx-dev-read16 (wrap 32 (+ a 2))) 16)))
(defun sgx-dev-read64 (a)
  (declare (type u32 a))
  (logior (sgx-dev-read32 a) (ash (sgx-dev-read32 (wrap 32 (+ a 4))) 32)))

(defun sgx-dev-write8 (a v)
  (declare (type u32 a) (type u8 v))
  (setf (aref *sgx-dev* (logand a +sgx-dev-mask+)) v)
  nil)
(defun sgx-dev-write16 (a v)
  (declare (type u32 a) (type u16 v))
  (sgx-dev-write8 a (ldb (byte 8 0) v)) (sgx-dev-write8 (wrap 32 (+ a 1)) (ldb (byte 8 8) v)))
(defun sgx-dev-write32 (a v)
  (declare (type u32 a) (type u32 v))
  (sgx-dev-write16 a (ldb (byte 16 0) v)) (sgx-dev-write16 (wrap 32 (+ a 2)) (ldb (byte 16 16) v)))
(defun sgx-dev-write64 (a v)
  (declare (type u32 a) (type u64 v))
  (sgx-dev-write32 a (ldb (byte 32 0) v)) (sgx-dev-write32 (wrap 32 (+ a 4)) (ldb (byte 32 32) v)))
