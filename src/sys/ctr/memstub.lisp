;;;; memstub.lisp - a stand-in of the ctr branch's CTR-PADDR->VADDR, for the pica branch alone: counted, said once.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; The GPU reads guest memory at physical addresses (command lists, vertex
;;;; arrays, textures, frame buffers); the machine's CTR-PADDR->VADDR (the
;;;; ctr branch's mem.lisp) says where the process sees one. Until the two
;;;; branches merge this file stands in for it with GSP's fixed windows
;;;; only: VRAM at #x1F000000 and the first 128 MiB of FCRAM in the linear
;;;; heap at #x14000000 [SCARLETNX] (services/gsp.c, gx_physical, run the
;;;; other way). The lead removes this file at the merge.

(in-package :sys.ctr)

(declaim (type u32 *memstub-calls* *memstub-said*))
(defparameter *memstub-calls* 0)
(defparameter *memstub-said* 0)

(defun ctr-paddr->vaddr (paddr)
  "the virtual address where the application sees physical PADDR, 0 when it sees none (a stand-in)"
  (declare (type u32 paddr))
  (setq *memstub-calls* (wrap 32 (+ *memstub-calls* 1)))
  (when (= *memstub-said* 0)
    (setq *memstub-said* 1)
    (say 0 "ctr: ctr-paddr->vaddr is not described yet (src/sys/ctr/memstub.lisp): GSP's fixed windows only"))
  (cond ((and (>= paddr #x18000000) (< paddr #x18600000)) (+ #x1F000000 (- paddr #x18000000)))
        ((and (>= paddr #x20000000) (< paddr #x28000000)) (+ #x14000000 (- paddr #x20000000)))
        (t 0)))
